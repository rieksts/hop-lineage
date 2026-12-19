"""Minimal OpenLineage receiver for Hop lineage UAT on low-memory hosts.

Accepts POST /api/v1/lineage, stores each event as a JSON file and prints a
one-line summary. It does not validate events against the OpenLineage spec and
has no UI; use it to check that Hop emits events, not as a Marquez substitute.

    python3 -I lineage_receiver.py --port 5000 --out events

It listens on 127.0.0.1 unless --host or LINEAGE_BIND_HOST says otherwise
(0.0.0.0 for every interface, when Hop runs on another machine). There is no
authentication: open it only on a trusted network. Needs Python 3.12+.
"""

import sys

# Before any other import: on an old Python the next imports could fail
# (ThreadingHTTPServer is 3.7+). This whole file must parse on Python 3.6
# (tests/test_python_version.py checks it), so the message below is shown
# instead of a SyntaxError.
if sys.version_info < (3, 12):
    sys.stderr.write("Python 3.12 or later is required (found %d.%d)\n" % tuple(sys.version_info[:2]))
    sys.exit(2)

import argparse  # noqa: E402
import datetime  # noqa: E402
import json  # noqa: E402
import os  # noqa: E402
import pathlib  # noqa: E402
import re  # noqa: E402
import socket  # noqa: E402
import uuid  # noqa: E402
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer  # noqa: E402

LINEAGE_PATH = "/api/v1/lineage"
MAX_BODY_BYTES = 1024 * 1024  # a Hop event is a few KiB
SOCKET_TIMEOUT_SECONDS = 10
MAX_LINE_BYTES = 1024  # chunk-size and trailer lines
DEFAULT_HOST = "127.0.0.1"
# After an error reply with an unread body: how much more to read and drop,
# and for how long, before closing (see LineageHandler._drain).
DRAIN_MAX_BYTES = 16 * 1024 * 1024
DRAIN_TIMEOUT_SECONDS = 2


class BadRequest(Exception):
    """The request body is not framed correctly (answered with 400)."""


class BodyTooLarge(Exception):
    """The request body exceeds the limit (answered with 413)."""


def _read_line(rfile):
    line = rfile.readline(MAX_LINE_BYTES + 1)
    if len(line) > MAX_LINE_BYTES or not line.endswith(b"\n"):
        raise BadRequest("line too long or connection closed")
    return line


def _read_exactly(rfile, size):
    data = rfile.read(size)
    if len(data) != size:
        raise BadRequest("body shorter than announced")
    return data


def read_body(rfile, headers, limit=MAX_BODY_BYTES):
    """Read a request body sent with Content-Length or chunked encoding.

    Raises BadRequest for malformed framing and BodyTooLarge past `limit`.
    """
    if "chunked" in headers.get("Transfer-Encoding", "").lower():
        chunks = []
        total = 0
        while True:
            size_field = _read_line(rfile).split(b";")[0].strip()
            if not re.fullmatch(rb"[0-9A-Fa-f]{1,8}", size_field):
                raise BadRequest("invalid chunk size")
            size = int(size_field, 16)
            if size == 0:
                # Skip optional trailers up to the terminating empty line.
                while _read_line(rfile) not in (b"\r\n", b"\n"):
                    pass
                return b"".join(chunks)
            total += size
            if total > limit:
                raise BodyTooLarge()
            chunks.append(_read_exactly(rfile, size))
            if _read_line(rfile) not in (b"\r\n", b"\n"):
                raise BadRequest("missing CRLF after chunk")
    length_field = headers.get("Content-Length")
    if length_field is None:
        return b""
    if not re.fullmatch(r"[0-9]{1,12}", length_field.strip()):
        raise BadRequest("invalid Content-Length")
    length = int(length_field)
    if length > limit:
        raise BodyTooLarge()
    return _read_exactly(rfile, length)


def event_file_name(event_type, now=None):
    """A unique, portable file name: timestamp, random suffix, event type.

    Only letters, digits, '-' and '_' survive from the event type, so it can
    neither leave the output folder nor be invalid on Windows.
    """
    stamp = (now or datetime.datetime.now()).strftime("%Y%m%dT%H%M%S%f")
    safe_type = re.sub(r"[^A-Za-z0-9_-]", "_", event_type)[:32] or "UNKNOWN"
    return f"{stamp}-{uuid.uuid4().hex[:8]}-{safe_type}.json"


def make_handler(out_dir, max_body=MAX_BODY_BYTES):
    class LineageHandler(BaseHTTPRequestHandler):
        # Applied to the socket by StreamRequestHandler: a client that stops
        # sending cannot hold a thread for ever.
        timeout = SOCKET_TIMEOUT_SECONDS

        def do_POST(self):
            if self.path != LINEAGE_PATH:
                self._reply(404, close=True)
                return
            try:
                body = read_body(self.rfile, self.headers, max_body)
            except BodyTooLarge:
                self._reply(413, close=True)
                return
            except BadRequest:
                self._reply(400, close=True)
                return
            try:
                event = json.loads(body)
            except ValueError:
                self._reply(400)
                return
            if not isinstance(event, dict):
                self._reply(400)
                return
            event_type = str(event.get("eventType", "UNKNOWN"))
            try:
                (out_dir / event_file_name(event_type)).write_bytes(body)
            except OSError as exc:
                print(f"Cannot store event: {exc}", flush=True)
                self._reply(500)
                return
            job = event.get("job")
            if not isinstance(job, dict):
                job = {}
            print(event_type, job.get("namespace"), job.get("name"), flush=True)
            self._reply(201)

        def _reply(self, status, close=False):
            # close: the body may be unread, so the connection cannot be reused.
            if close:
                self.close_connection = True
            self.send_response(status)
            self.send_header("Content-Length", "0")
            if close:
                self.send_header("Connection", "close")
            self.end_headers()
            if close:
                self._drain()

        def _drain(self):
            """Lingering close: stop sending, then read and drop what the
            client still sends. Closing a socket with unread data makes the
            OS send a TCP reset, and the client may then lose the reply it
            has not read yet (seen as "connection aborted" or "reset")."""
            try:
                self.wfile.flush()
                self.connection.shutdown(socket.SHUT_WR)
                self.connection.settimeout(DRAIN_TIMEOUT_SECONDS)
                remaining = DRAIN_MAX_BYTES
                while remaining > 0:
                    data = self.rfile.read1(min(64 * 1024, remaining))
                    if not data:
                        break
                    remaining -= len(data)
            except OSError:
                pass  # timeout or the client went away: close anyway

        def log_message(self, format, *args):
            pass  # the one-line summary above is enough

    return LineageHandler


def make_server(host, port, out_dir, max_body=MAX_BODY_BYTES):
    out_dir = pathlib.Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    return ThreadingHTTPServer((host, port), make_handler(out_dir, max_body))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--host",
        default=os.environ.get("LINEAGE_BIND_HOST") or DEFAULT_HOST,
        help="interface to listen on (default: LINEAGE_BIND_HOST or 127.0.0.1;"
        " 0.0.0.0 for every interface)",
    )
    parser.add_argument("--port", type=int, default=5000)
    parser.add_argument("--out", default="events", help="folder for event files")
    args = parser.parse_args(argv)
    server = make_server(args.host, args.port, args.out)
    print(f"Listening on http://{args.host}:{args.port}{LINEAGE_PATH}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()

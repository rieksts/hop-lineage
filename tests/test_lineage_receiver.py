import datetime
import http.client
import json
import pathlib
import socket
import sys
import tempfile
import threading
import time
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "src" / "python"))

import lineage_receiver  # noqa: E402

EVENT = {
    "eventType": "START",
    "eventTime": "2026-12-19T00:00:00Z",
    "run": {"runId": "0b6f3c1e-0000-4000-8000-000000000001"},
    "job": {"namespace": "hop-samples", "name": "lineage-example"},
    "producer": "test",
}


class LineageReceiverTest(unittest.TestCase):
    MAX_BODY = 4096

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.out = pathlib.Path(self.tmp.name)
        self.server = lineage_receiver.make_server(
            "127.0.0.1", 0, self.out, max_body=self.MAX_BODY
        )
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.tmp.cleanup()

    def post(self, path, body, chunked=False):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        headers = {"Content-Type": "application/json"}
        if chunked:
            conn.request("POST", path, body=iter([body[:10], body[10:]]),
                         headers=headers, encode_chunked=True)
        else:
            conn.request("POST", path, body=body, headers=headers)
        status = conn.getresponse().status
        conn.close()
        return status

    def test_stores_event_and_returns_201(self):
        body = json.dumps(EVENT).encode()
        self.assertEqual(self.post("/api/v1/lineage", body), 201)
        files = list(self.out.glob("*-START.json"))
        self.assertEqual(len(files), 1)
        self.assertEqual(json.loads(files[0].read_bytes()), EVENT)

    def test_accepts_chunked_body(self):
        body = json.dumps(EVENT).encode()
        self.assertEqual(self.post("/api/v1/lineage", body, chunked=True), 201)
        files = list(self.out.glob("*.json"))
        self.assertEqual(len(files), 1)
        self.assertEqual(json.loads(files[0].read_bytes()), EVENT)

    def test_rejects_other_paths(self):
        self.assertEqual(self.post("/other", b"{}"), 404)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_rejects_invalid_json(self):
        self.assertEqual(self.post("/api/v1/lineage", b"not json"), 400)
        self.assertEqual(self.post("/api/v1/lineage", b"[1, 2]"), 400)
        self.assertEqual(list(self.out.iterdir()), [])

    def raw(self, request):
        """Send raw bytes; return the status code, or None without a reply."""
        with socket.create_connection(("127.0.0.1", self.port), timeout=5) as sock:
            sock.sendall(request)
            sock.shutdown(socket.SHUT_WR)
            reply = b""
            while True:
                data = sock.recv(4096)
                if not data:
                    break
                reply += data
        if not reply:
            return None
        return int(reply.split(b" ", 2)[1])

    def test_rejects_invalid_content_length(self):
        for value in (b"abc", b"-1", b"1e3"):
            with self.subTest(value=value):
                request = (b"POST /api/v1/lineage HTTP/1.1\r\nHost: x\r\n"
                           b"Content-Length: " + value + b"\r\n\r\n{}")
                self.assertEqual(self.raw(request), 400)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_rejects_short_body(self):
        request = (b"POST /api/v1/lineage HTTP/1.1\r\nHost: x\r\n"
                   b"Content-Length: 100\r\n\r\n{}")
        self.assertEqual(self.raw(request), 400)

    def test_rejects_invalid_chunk_size(self):
        for size in (b"zz", b"", b"123456789"):
            with self.subTest(size=size):
                request = (b"POST /api/v1/lineage HTTP/1.1\r\nHost: x\r\n"
                           b"Transfer-Encoding: chunked\r\n\r\n" + size + b"\r\n{}\r\n0\r\n\r\n")
                self.assertEqual(self.raw(request), 400)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_rejects_large_body_with_413(self):
        body = json.dumps({"eventType": "START", "pad": "x" * self.MAX_BODY}).encode()
        self.assertEqual(self.post("/api/v1/lineage", body), 413)
        self.assertEqual(self.post("/api/v1/lineage", body, chunked=True), 413)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_accepts_body_at_the_limit(self):
        event = dict(EVENT)
        event["pad"] = ""
        size = len(json.dumps(event).encode())
        event["pad"] = "x" * (self.MAX_BODY - size)
        body = json.dumps(event).encode()
        self.assertEqual(len(body), self.MAX_BODY)
        self.assertEqual(self.post("/api/v1/lineage", body), 201)

    def test_error_replies_survive_a_late_body(self):
        # The server answers 413 and 404 before reading the body. If it then
        # closed at once, a body arriving afterwards made the OS reset the
        # connection and the client lost the reply. Reproduce that timing:
        # headers first, the body only after the server has replied.
        cases = (
            (b"/api/v1/lineage", b"x" * (self.MAX_BODY + 1), 413),
            (b"/other", b"{}", 404),
        )
        for path, body, status in cases:
            with self.subTest(path=path):
                head = (b"POST " + path + b" HTTP/1.1\r\nHost: x\r\n"
                        b"Content-Length: " + str(len(body)).encode() + b"\r\n\r\n")
                with socket.create_connection(("127.0.0.1", self.port), timeout=5) as sock:
                    sock.sendall(head)
                    time.sleep(0.3)  # the server replies in the meantime
                    sock.sendall(body)
                    time.sleep(0.3)  # an RST, if any, arrives in the meantime
                    sock.shutdown(socket.SHUT_WR)
                    reply = b""
                    while True:
                        data = sock.recv(4096)
                        if not data:
                            break
                        reply += data
                self.assertTrue(reply.startswith(b"HTTP/1.0 " + str(status).encode()), reply)

    def test_unsafe_event_type_gives_safe_file_name(self):
        for event_type in ("../../evil", "a/b", "C:\\x", "a:b*?", "", "x" * 100):
            with self.subTest(event_type=event_type):
                event = dict(EVENT, eventType=event_type)
                self.assertEqual(self.post("/api/v1/lineage", json.dumps(event).encode()), 201)
        files = list(self.out.iterdir())
        self.assertEqual(len(files), 6)
        for path in files:
            self.assertEqual(path.parent, self.out)
            self.assertRegex(path.name, r"^[0-9T]+-[0-9a-f]{8}-[A-Za-z0-9_-]{1,32}\.json$")

    def test_non_object_job_is_accepted(self):
        event = dict(EVENT, job="not an object")
        self.assertEqual(self.post("/api/v1/lineage", json.dumps(event).encode()), 201)

    def test_idle_client_is_disconnected(self):
        self.server.RequestHandlerClass.timeout = 0.5
        try:
            with socket.create_connection(("127.0.0.1", self.port), timeout=5) as sock:
                sock.sendall(b"POST /api/v1/lineage HTTP/1.1\r\nHost: x\r\n"
                             b"Content-Length: 10\r\n\r\n{")
                # The server gives up after its timeout and closes the socket.
                sock.recv(4096)
        finally:
            self.server.RequestHandlerClass.timeout = lineage_receiver.SOCKET_TIMEOUT_SECONDS


class EventFileNameTest(unittest.TestCase):
    def test_same_time_and_type_give_different_names(self):
        now = datetime.datetime(2026, 12, 19, 12, 0, 0, 1)
        names = {lineage_receiver.event_file_name("START", now) for _ in range(100)}
        self.assertEqual(len(names), 100)


class MainTest(unittest.TestCase):
    def test_default_host_is_loopback(self):
        self.assertEqual(lineage_receiver.DEFAULT_HOST, "127.0.0.1")


if __name__ == "__main__":
    unittest.main()

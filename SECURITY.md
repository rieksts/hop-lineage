# Security policy

## Supported versions

Only the latest release and the `main` branch get fixes.

## Reporting a vulnerability

Please report it privately through GitHub: open the repository's
**Security** tab and choose **Report a vulnerability**. Do not open a public
issue. Include the script or file, the platform and the steps to reproduce.
You should get an answer within a week.

## Scope

This project sets up a lineage UAT on a trusted network. By design, Marquez
and the minimal receiver have no authentication, and the Docker database
uses Marquez's fixed default credentials; see the README's Security section.
Reports about those defaults are welcome when a script makes them more
exposed than documented (for example, listening on the LAN without
`LINEAGE_BIND_HOST`). Vulnerabilities in Apache Hop or Marquez themselves
belong to those projects.

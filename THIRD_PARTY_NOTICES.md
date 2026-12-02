# Third-Party Notices

DiskTidy includes the following third-party software inside the app bundle
(`DiskTidy.app/Contents/Resources/mole`).

## Mole 1.73.0

- Project: https://github.com/tw93/Mole (homepage: https://mole.fit)
- Copyright: Mole contributors
- License: GNU General Public License v3.0 (full text in `LICENSE`)
- Corresponding source: https://github.com/tw93/Mole/archive/refs/tags/V1.73.0.tar.gz

The bundled copy is the unmodified Homebrew build of that release. Most of Mole
is bash scripts, which are their own source. The two compiled helpers
(`bin/analyze-go`, `bin/status-go`) are built from the Go sources in the
tagged release above. On request, the maintainer of DiskTidy will also provide
that exact source archive directly, for at least three years from the date of
each DiskTidy release.

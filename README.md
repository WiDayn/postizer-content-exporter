# Postizer Content Exporter

Content Exporter is a Postizer resource bundle containing one gRPC plugin. It
adds an admin plugin action that exports posts, pages, media metadata, and media
files into a downloadable ZIP archive.

## Release

Push a version tag to build and publish the installable resource-pack ZIP:

```bash
git tag v1.0.0
git push origin v1.0.0
```

The GitHub Actions workflow builds plugin binaries for Linux, macOS, and
Windows, packages them into `content-exporter-vX.X.X.zip`, writes
`SHA256SUMS`, and attaches both files to the GitHub Release.

## Local Build

This repository uses Postizer's `pluginrpc` package. When this skeleton lives
inside the Postizer repository, `go.mod` points at the local checkout. In a
standalone clone, either place Postizer at `../Postizer` and update the replace
directive, or run:

```bash
go mod edit -replace=postizer=/path/to/Postizer
pwsh scripts/build-release-asset.ps1
```

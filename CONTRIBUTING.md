# Contributing

## Releases

Users call the workflows at `@v1`, so a push to `main` doesn't reach them
until it is released.

Each release gets its own fixed tag, `v1.0.0`, `v1.1.0` and so on. The
`v1` tag points at the latest of them. To release:

```bash
git tag -a v1.1.0 -m "v1.1.0"
git tag -f v1 v1.1.0
git push origin v1.1.0
git push -f origin v1
```

Never move a fixed tag; people pin to them.

Bump the major version (`v2`, then point a new `v2` tag at it) when a
change can break existing callers: an input removed or renamed, a default
changed, or an output that now means something else. Leave `v1` where it
is, and change the examples in `README.md` and the workflow comments to
`@v2`.

The workflows fetch their scripts at `job.workflow_sha`, so a tag covers
the scripts too.

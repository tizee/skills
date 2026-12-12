# Upstream sync

Source: `tommy0103/obelisk`, `skill-doc/`, at `eeeda75e6a9b0ef6a03c8086ff71f3ff05f89413` (AGPL-3.0-only; see LICENSE).
Runtime fork: `tizee/obelisk`. This skill does not install the CLI or index data itself.

When updating, fetch `upstream` in the runtime fork. Review `git diff <old-pin>..upstream/main -- skill-doc/ LICENSE`, apply those changes here, and keep the local name, Zhu source filter and runtime requirement. Update the pin after testing a Zhu-only query with the matching fork build.

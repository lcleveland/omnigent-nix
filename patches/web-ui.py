# The prebuilt web UI tells users to run `omni setup`, which this build removes: point at the NixOS
# option instead. Patterns allow for minified names; any that stops matching fails the build.
# shortcut: shows a generic `<family>`, not the harness's own name; interpolate it if users ask.
import pathlib
import re
import sys

OPT = "programs.omnigent.harnesses.<family>.enable = true"
JSX = r"\(0,\w+\.jsx\)"
REWRITES = [
    # Databricks gateway: its credential is only set up by `omni setup`, so say it's unavailable.
    (
        r"`Run this in a terminal on `,(\w+),`, then come back\.`\]\}\),"
        rf"{JSX}\(\w+,\{{command:`omni setup`,part:`copyOmniSetup`\}}\),"
        r"\(0,\w+\.jsxs\)\(`p`,\{className:`[^`]*`,children:\[`Choose `,\w+,"
        r"`, then the Databricks Unity Gateway credential\.`\]\}\)",
        r"`The Databricks Unity Gateway credential can't be set up on `,\1,` with this NixOS build.`]})",
    ),
    (
        rf"`Run `,({JSX}\(`code`,\{{className:`[^`]*`,children:)`omni setup`\}}\),` on `,(\w+),` to finish",
        rf"`Set `,\1`{OPT}`}}),` on `,\2,` and rebuild to finish",
    ),
    (
        rf"`Run `,({JSX}\(`code`,\{{className:`[^`]*`,children:)`omni setup`\}}\),` `,`on `,([\w?.]+),` to finish",
        rf"`Set `,\1`{OPT}`}}),` `,`on `,\2,` and rebuild to finish",
    ),
    (
        rf"` — run `,({JSX}\(`code`,\{{children:)`omni setup`\}}\),` on that machine\.`",
        rf"` — set `,\1`{OPT}`}}),` in that machine's NixOS config and rebuild.`",
    ),
    (
        rf"` — run `,{JSX}\(`code`,\{{children:`omni setup`\}}\),`, or upgrade the CLI directly on that machine\.`",
        "` — update its package in that machine's NixOS config and rebuild.`",
    ),
    (rf"`\) or`,` `,{JSX}\(`code`,\{{children:`omni setup`\}}\),` on that machine\.`", "`) on that machine.`"),
    # What's left are the copy buttons' commands.
    (r"`omni setup`", f"`{OPT}`"),
    (r"Copy omni setup", "Copy NixOS option"),
    (r"run setup in a terminal on that machine", "enable it in that machine's NixOS config and rebuild"),
]

texts = {f: f.read_text() for f in pathlib.Path(sys.argv[1]).glob("*.js")}
for old, new in REWRITES:
    total = 0
    for f, t in texts.items():
        texts[f], n = re.subn(old, new, t)
        total += n
    if total == 0:
        sys.exit(f"web UI text gone upstream: {old!r}")
for f, t in texts.items():
    if "omni setup" in t:
        sys.exit(f"{f.name} still mentions omni setup")
    f.write_text(t)

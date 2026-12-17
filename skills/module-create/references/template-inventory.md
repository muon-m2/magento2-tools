# Template Inventory

`references/surfaces.md` names the template of every file, next to the path it is written to. It is the
only map: look each file up there, and do not invent file content from prose.

Read this file only when a template seems to be missing:

- Many templates belong to another skill, so that a new module and a later change get the same code:
  `admin-form`, `admin-listing`, `webapi`, `graphql`, `message-queue`, `cli-command`, `eav-attribute` and
  `frontend`. `surfaces.md` writes those as `{skill}/templates/{file}`.
- `templates/LICENSE.txt` is a proprietary EULA. When the composer `license` field is an SPDX id, write
  that license's text instead.
- `templates/gitignore` is written to the module root as `.gitignore`.
- The per-file copyright header is not a template: `context/scripts/add-license-headers.sh` stamps it in
  Step 5 (see `context/references/module-hygiene.md`).
- `README.md`, `CHANGELOG.md` and `docs/` have no template here: `docs` writes them in Step 6.

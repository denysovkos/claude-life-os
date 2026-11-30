#!/usr/bin/env bash
# Builds dist/life-os.zip and dist/life-os.skill: the one skill a person uploads to Claude.
#
# claude.ai takes a new skill as a zip whose top folder contains SKILL.md, and replaces an
# installed skill only from a .skill file, which is the same archive under another name.
# Both are built from one zip, so they never differ. The setup workflow
# also needs the database migrations, the packs, the Apps Script and the docs, so they are
# copied into life-os/assets/ here. The person never needs the repository itself.
#
# Usage: scripts/package_skills.sh     (needs zip)
set -euo pipefail
cd "$(dirname "$0")/.."

rm -rf dist && mkdir -p dist/stage
cp -R skills/life-os dist/stage/life-os
cp LICENSE dist/stage/life-os/LICENSE

assets=dist/stage/life-os/assets
mkdir -p "$assets/apps-script"
cp DISCLAIMER.md "$assets/DISCLAIMER.md"
cp -R supabase/migrations supabase/seed "$assets/"
cp -R packs "$assets/packs"
cp -R docs "$assets/docs"
cp apps-script/Code.gs apps-script/appsscript.json "$assets/apps-script/"
mkdir -p "$assets/tests" && cp tests/sql/*.sql "$assets/tests/"

(cd dist/stage && zip -qr ../life-os.zip life-os)
cp dist/life-os.zip dist/life-os.skill
rm -rf dist/stage
echo dist/life-os.zip
echo dist/life-os.skill

#!/usr/bin/env bash

if [ "$USER" = "root" ]; then
    echo "Do not run this script as root"
    exit 1
fi

directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
claude_dir="/home/$USER/.claude"

mkdir -p "$claude_dir/skills"
ln -sf "$directory/claude/CLAUDE.md" "$claude_dir/CLAUDE.md"

for skill_dir in "$directory"/claude/skills/*/; do
    skill_name=$(basename "$skill_dir")
    ln -sfn "${skill_dir%/}" "$claude_dir/skills/$skill_name"
done

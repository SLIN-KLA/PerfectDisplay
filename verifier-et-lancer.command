#!/bin/zsh -l
# Lance PerfectDisplay : recompile, réinstalle dans ~/Applications et ouvre la vraie app.
# (Avant, ce script lançait une version de développement avec ses propres réglages : source de confusion.)
cd "$(dirname "$0")" || exit 1
exec ./installer-app.command

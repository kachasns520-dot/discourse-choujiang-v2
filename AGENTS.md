# PROJECT KNOWLEDGE BASE

**Generated:** 2026-03-03T02:50:45Z
**Commit:** N/A (not a git worktree)
**Branch:** N/A

## OVERVIEW
Discourse lottery plugin (`discourse-choujiang`) with scheduled draws, participant sync, and gamification points charging/refunds.

## STRUCTURE
```
choujiang/
├── plugin.rb                    # Discourse hooks + validator wiring
├── lib/choujiang.rb             # Core domain logic (parse, schedule, draw, announce)
├── lib/discourse_choujiang/     # Shared utility modules
├── jobs/                        # Draw scheduler + draw executor
├── db/migrate/                  # ChoujiangRecord / ChoujiangParticipant schema
├── config/settings.yml          # Site settings surface
├── config/locales/              # i18n keys (client/server, EN/ZH)
└── assets/javascripts/discourse/ # Composer modal + post card rendering
```

## WHERE TO LOOK
| Task | Location | Notes |
|------|----------|-------|
| Hook behavior on create/edit/delete | `plugin.rb` | `on(:post_created|edited|destroyed|recovered)` |
| Edit validation + edit-cost logic | `lib/choujiang.rb` | `validate_edit!`, `apply_edit_cost` |
| Participant validation + duplicate guard | `lib/choujiang.rb` | `validate_participation!`, `sync_participant` |
| Points read/write integration | `lib/discourse_choujiang/gamification_points.rb` | raw SQL against gamification tables |
| Winner selection + announcement side effects | `lib/choujiang.rb` + `jobs/regular/execute_choujiang_draw.rb` | title/tag/topic lock changes |
| Admin setting visibility/labels | `config/settings.yml` + `config/locales/server*.yml` | `depends_on`/`depends_behavior` + `site_settings.*` labels |

## CONVENTIONS
- Chinese domain keys are first-class (`[抽奖]`, `抽奖名称`, `开奖时间`); parsing regex depends on them.
- Settings are source-of-truth for runtime behavior (`choujiang_allow_edit`, `choujiang_edit_cost`, tags, timezone).
- Participant point deduction and refund are asymmetric by lifecycle: deduct on join, refund only before draw.
- Use `client.*.yml` for JS-facing strings and `server.*.yml` for backend validation/admin labels.

## ANTI-PATTERNS (THIS PROJECT)
- Do not run participation validation on first-post edits; only new replies should hit participation gates.
- Do not assume `depends_on` hides settings in admin UI; add `depends_behavior: "hidden"` when hiding is required.
- Do not remove `site_settings.*` i18n keys when adding settings; admin will show raw keys/missing labels.
- Do not change draw parsing format casually; regex parsing is brittle and impacts scheduling/validation.

## UNIQUE STYLES
- Runtime model classes are defined in plugin initialization flow.
- Jobs are plugin-local and coupled to `ChoujiangRecord` locking semantics.
- Validation messages are multilingual and mixed between JS and server namespaces.

## COMMANDS
```bash
# Syntax/yaml sanity checks used in this repo
ruby -c plugin.rb
ruby -c lib/choujiang.rb
ruby -e "require 'yaml'; YAML.load_file('config/settings.yml')"

# Typical in-container verification pattern
docker exec app bash -lc "cd /var/www/discourse && su discourse -c 'RAILS_ENV=production LOAD_PLUGINS=1 bundle exec rails r plugins/discourse-choujiang/verify_edit_settings_and_cost.rb'"
```

## NOTES
- This workspace is not a git worktree; avoid assuming branch/commit metadata.
- Environment may intermittently throw `MiniRacer::ScriptTerminatedError`; retry rails-runner probes when needed.

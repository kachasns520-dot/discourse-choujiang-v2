# LOCALES KNOWLEDGE BASE

## OVERVIEW
Localization split for frontend runtime strings and backend/admin messages.

## WHERE TO LOOK
| Task | Location | Notes |
|------|----------|-------|
| JS UI labels/errors | `client.en.yml`, `client.zh_CN.yml` | keys under `js.*` |
| Server validation/errors | `server.en.yml`, `server.zh_CN.yml` | keys under `choujiang.*` |
| Admin site setting labels | `server.en.yml`, `server.zh_CN.yml` | keys under `site_settings.*` |
| Legacy/shared zh strings | `zh_CN.yml` | keep compatibility for old keys |

## CONVENTIONS
- Any new setting in `config/settings.yml` needs matching `site_settings.<key>` translations.
- Keep EN/ZH key sets in sync.
- Keep client and server namespaces separate to avoid missing-key confusion.

## ANTI-PATTERNS
- Do not add backend-only keys into client locale files.
- Do not delete old keys used by existing rendered posts without migration path.

## COMMANDS
```bash
ruby -e "require 'yaml'; Dir['config/locales/*.yml'].each { |f| YAML.load_file(f) }; puts 'locale yaml ok'"
docker exec app bash -lc "cd /var/www/discourse && su discourse -c 'RAILS_ENV=production bundle exec rails r \"puts I18n.t(%q(site_settings.choujiang_allow_edit), locale: :en); puts I18n.t(%q(site_settings.choujiang_allow_edit), locale: :zh_CN)\"'"
```

## NOTES
- Admin setting labels come from `site_settings.*` keys in server locale files, not client locale files.
- Missing setting labels usually indicate key mismatch, not load-order issues.

# JOBS KNOWLEDGE BASE

## OVERVIEW
Background execution for due draws and winner finalization.

## STRUCTURE
```
jobs/
├── auto_choujiang_draw.rb         # periodic scanner/enqueuer
└── regular/execute_choujiang_draw.rb # single-topic draw executor
```

## WHERE TO LOOK
| Task | Location | Notes |
|------|----------|-------|
| Scan frequency/selection | `auto_choujiang_draw.rb` | due records query + enqueue |
| Draw transaction boundary | `regular/execute_choujiang_draw.rb` | lock + execute flow |
| Winner notification side effects | `regular/execute_choujiang_draw.rb` | title/tag/topic updates |

## CONVENTIONS
- Executor must be idempotent for repeated scheduling attempts.
- Prefer record/topic locking semantics before mutating draw state.

## ANTI-PATTERNS
- Do not mutate draw state without checking `record.drawn`.
- Do not perform long-running unrelated tasks in draw transaction.

## COMMANDS
```bash
ruby -c jobs/auto_choujiang_draw.rb
ruby -c jobs/regular/execute_choujiang_draw.rb
docker exec app bash -lc "cd /var/www/discourse && su discourse -c 'RAILS_ENV=production LOAD_PLUGINS=1 bundle exec rails r plugins/discourse-choujiang/test_lottery_full_scenarios.rb'"
```

## NOTES
- `auto_choujiang_draw.rb` and scheduled enqueue in `lib/choujiang.rb` can both trigger draw jobs; keep executor idempotent.
- Keep announcement/locking side effects inside executor path to avoid divergent behavior.

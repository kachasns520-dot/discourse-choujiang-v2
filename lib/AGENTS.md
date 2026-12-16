# LIB KNOWLEDGE BASE

## OVERVIEW
Core backend logic for parsing lottery posts, enforcing rules, and executing side effects.

## STRUCTURE
```
lib/
├── choujiang.rb                 # Main domain orchestrator
└── discourse_choujiang/
    ├── gamification_points.rb   # Points SQL adapter
    └── participant_filter.rb    # Min-points candidate filter
```

## WHERE TO LOOK
| Task | Location | Notes |
|------|----------|-------|
| Edit save checks | `choujiang.rb` | `validate_edit!` |
| Edit-cost deduction | `choujiang.rb` | `apply_edit_cost` |
| Post content parsing | `choujiang.rb` | `parse_choujiang_info` regexes |
| Participant sync + fee deduction | `choujiang.rb` | `sync_participant` transaction |
| Winner selection + announcement | `choujiang.rb` | `select_winners`, `announce_winners` |
| Points IO | `discourse_choujiang/gamification_points.rb` | direct SQL + upsert-style updates |

## CONVENTIONS
- Gate by `SiteSetting.choujiang_enabled` and topic tag before any mutation.
- Treat `post_number == 1` as activity post; replies are participation records.
- Use `cost_paid` for refund correctness; never recompute from current setting on delete.

## ANTI-PATTERNS
- Do not deduce eligibility from client data; re-parse `topic.first_post` on backend validation.
- Do not deduct points outside transaction flow for participant join.
- Do not bypass draw-state guards (`record.drawn`) on edit/delete paths.

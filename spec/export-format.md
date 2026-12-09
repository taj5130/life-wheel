# Life Wheel export file, version 1

One UTF-8 JSON object. Example: [`export-example.json`](export-example.json).

```json
{
  "format": "life-wheel",
  "version": 1,
  "exportedAt": "2026-12-09T18:30:00Z",
  "areas": [
    { "id": "…", "parentId": null, "name": "Health & body", "sortOrder": 0, "defaultImportance": 5,
      "archivedAt": null, "createdAt": "…", "updatedAt": "…" }
  ],
  "checkIns": [
    { "id": "…", "date": "2026-12-03", "reflection": "…", "createdAt": "…", "updatedAt": "…",
      "items": [ { "areaId": "…", "score": 6, "importance": 5, "note": null } ] }
  ]
}
```

- Timestamps are ISO 8601 in UTC with a `Z`. `date` is a calendar date with no time zone.
- `areas` includes archived areas (`archivedAt` set), so history keeps its names.
- Writers: keys in the order above, arrays in tree / date order, pretty-printed with 2 spaces.

## Validation on import

Reject the whole file, changing nothing, with a message naming the first problem, if any of these fail:

| Rule | Message |
|---|---|
| Parses as JSON object | "This isn't a Life Wheel export file." |
| `format` is `"life-wheel"` | "This isn't a Life Wheel export file." |
| `version` is 1 | "This file is from a newer version of Life Wheel. Update the app and try again." (if > 1) |
| `areas`, `checkIns` are arrays | "The file is damaged: …" plus the field |
| Every `id` is a non-empty string ≤ 64 chars, unique within its array | "The file is damaged: duplicate or missing id." |
| Area `name` is 1–60 characters after trimming | "The file is damaged: an area has no name." |
| `parentId` is null or the id of another area in the file; no cycles | "The file is damaged: an area's parent is missing." |
| `defaultImportance`, item `importance` are integers 0–5 | "The file is damaged: importance out of range." |
| item `score` is null or an integer 0–10 | "The file is damaged: score out of range." |
| `date` matches `YYYY-MM-DD` and is a real date | "The file is damaged: bad check-in date." |
| item `areaId` refers to an area in the file | "The file is damaged: a check-in refers to a missing area." |

Lenient on: unknown extra keys (ignored), missing `note` / `reflection` (empty), missing
`createdAt` / `updatedAt` (use `exportedAt`), `sortOrder` missing (use array position).

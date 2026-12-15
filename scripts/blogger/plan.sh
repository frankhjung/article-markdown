#!/usr/bin/env bash
# Pure planning-stage helpers for Blogger publishing.

# Build a deterministic Publish Plan JSON object from title-match JSON records.
# This function always prints a JSON object and exits with status 0.
blogger_plan_from_matches_json() {
  local -r title="$1"
  local -r matches_json="$2"
  local normalized_matches

  if ! normalized_matches="$(
    jq -c '
      if type == "array" then
        map({
          id: ((.id // "") | tostring),
          status: ((.status // "") | tostring)
        })
      else
        error("expected JSON array")
      end
    ' <<<"${matches_json}" 2>/dev/null
  )"; then
    jq -n --arg title "${title}" '
      {
        action: "abort",
        title: $title,
        post_id: null,
        reason: "Invalid match input JSON; refusing to publish.",
        matches: []
      }
    '
    return 0
  fi

  jq -n --arg title "${title}" --argjson matches "${normalized_matches}" '
    def draft_ids:
      [
        $matches[]
        | select(.status == "DRAFT")
        | .id
        | select(length > 0)
      ];
    def non_draft_entries:
      [
        $matches[]
        | select(.status != "DRAFT")
        | "id=\(.id) status=\(.status)"
      ];
    def invalid_draft_entries:
      [
        $matches[]
        | select(.status == "DRAFT" and (.id | length) == 0)
      ];
    if (non_draft_entries | length) > 0 then
      {
        action: "abort",
        title: $title,
        post_id: null,
        reason:
          "Refusing to modify non-draft Post(s) titled \"" +
          $title +
          "\": " +
          (non_draft_entries | join(", ")),
        matches: $matches
      }
    elif (invalid_draft_entries | length) > 0 then
      {
        action: "abort",
        title: $title,
        post_id: null,
        reason:
          "Draft Post match missing id for title \"" +
          $title +
          "\".",
        matches: $matches
      }
    elif (draft_ids | length) > 1 then
      {
        action: "abort",
        title: $title,
        post_id: null,
        reason:
          "Multiple Draft Posts (" +
          ((draft_ids | length) | tostring) +
          ") share title \"" +
          $title +
          "\": " +
          (draft_ids | join(", ")),
        matches: $matches
      }
    elif (draft_ids | length) == 1 then
      {
        action: "update",
        title: $title,
        post_id: (draft_ids[0]),
        reason: "Exactly one Draft Post matched title.",
        matches: $matches
      }
    elif ($matches | length) == 0 then
      {
        action: "create",
        title: $title,
        post_id: null,
        reason: "No existing Posts matched title.",
        matches: $matches
      }
    else
      {
        action: "abort",
        title: $title,
        post_id: null,
        reason: "Unexpected match state; refusing to publish.",
        matches: $matches
      }
    end
  '
}

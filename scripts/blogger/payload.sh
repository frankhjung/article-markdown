#!/usr/bin/env bash
# Pure payload-stage helpers for Blogger publishing.

if ! declare -F log_error >/dev/null 2>&1; then
  log_error() {
    printf 'Error: %s\n' "$1" >&2
  }
fi

# Extract Post Payload HTML from a Compiled Article HTML file.
# Keeps external HTTPS <script src="https://...">...</script> from <head>
# and inner <body> content minus <header id="title-block-header">...</header>
# and any <style>...</style> blocks.
blogger_payload_extract_post_payload() {
  local -r source_file="$1"
  local -r out_file="$2"

  sed -E \
    -e 's@(<(head|body)[^>]*>)([^[:space:]])@\1\n\3@gI' \
    -e 's@([^[:space:]])(</?(head|body|script|style|header)([[:space:]>]))@\1\n\2@gI' \
    -e 's@(</(head|body|script|style|header)>)([^[:space:]])@\1\n\3@gI' \
    "${source_file}" |
    awk '
    BEGIN {
      in_head = 0
      in_head_script = 0
      head_script = ""
      in_body = 0
      skip_header = 0
      skip_style = 0
    }

    function lower(s) {
      return tolower(s)
    }

    !in_head && !in_body && lower($0) ~ /<head([[:space:]>]|$)/ {
      in_head = 1
      if (lower($0) ~ /<\/head>/) {
        in_head = 0
      }
      next
    }

    in_head {
      if (lower($0) ~ /<\/head>/) {
        if (in_head_script) {
          in_head_script = 0
          head_script = ""
        }
        in_head = 0
        next
      }

      if (in_head_script) {
        head_script = head_script "\n" $0
        if (lower($0) ~ /<\/script>/) {
          if (lower(head_script) ~ /^[[:space:]]*<script[^>]*[[:space:]]src=["'\'']https:\/\//) {
            print head_script
          }
          in_head_script = 0
          head_script = ""
        }
        next
      }

      if (lower($0) ~ /<script([[:space:]>]|$)/) {
        head_script = $0
        if (lower($0) ~ /<\/script>/) {
          if (lower(head_script) ~ /^[[:space:]]*<script[^>]*[[:space:]]src=["'\'']https:\/\//) {
            print head_script
          }
          head_script = ""
        } else {
          in_head_script = 1
        }
        next
      }
      next
    }

    !in_body && lower($0) ~ /<body([[:space:]>]|$)/ {
      in_body = 1
      line = $0
      sub(/^.*<[bB][oO][dD][yY][^>]*>/, "", line)
      if (line == "") {
        next
      }
      $0 = line
    }

    in_body {
      if (lower($0) ~ /<\/body>/) {
        line = $0
        sub(/<\/[bB][oO][dD][yY]>.*$/, "", line)
        in_body = 0
        if (line != "" && !skip_header && !skip_style) {
          print line
        }
        next
      }

      if (skip_style) {
        if (lower($0) ~ /<\/style>/) {
          skip_style = 0
        }
        next
      }

      if (skip_header) {
        if (lower($0) ~ /<\/header>/) {
          skip_header = 0
        }
        next
      }

      if (lower($0) ~ /^[[:space:]]*<style([[:space:]>]|$)/) {
        if (lower($0) !~ /<\/style>/) {
          skip_style = 1
        }
        next
      }

      if (lower($0) ~ /<header[^>]*[[:space:]]id=["'\'']title-block-header["'\'']/) {
        if (lower($0) !~ /<\/header>/) {
          skip_header = 1
        }
        next
      }

      print $0
    }
  ' >"${out_file}"

  sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "${out_file}"
  if [[ -s "${out_file}" ]]; then
    sed -i '1{/^[[:space:]]*$/d;}' "${out_file}"
  fi
}

# Extract src attribute values for all <tag_name ...> tags in an HTML file.
blogger_payload_extract_tag_srcs() {
  local -r html_file="$1"
  local -r tag_name="$2"
  local -r emit_missing="$3"

  awk -v tag_name="${tag_name}" -v emit_missing="${emit_missing}" '
    BEGIN {
      in_tag = 0
      tag = ""
      open_re = "<" tolower(tag_name) "([[:space:]]|>)"
    }
    {
      line = $0
      while (line != "") {
        if (!in_tag) {
          if (match(tolower(line), open_re)) {
            line = substr(line, RSTART)
            if (match(line, />/)) {
              tag_end = RSTART
              tag = substr(line, 1, tag_end)
              line = substr(line, tag_end + 1)
              process_tag(tag)
            } else {
              tag = line
              in_tag = 1
              line = ""
            }
          } else {
            line = ""
          }
        } else {
          if (match(line, />/)) {
            tag_end = RSTART
            tag = tag " " substr(line, 1, tag_end)
            in_tag = 0
            line = substr(line, tag_end + 1)
            process_tag(tag)
            tag = ""
          } else {
            tag = tag " " line
            line = ""
          }
        }
      }
    }
    function process_tag(t,    m) {
      if (match(t, /[[:space:]]src="[^"]*"/)) {
        m = substr(t, RSTART, RLENGTH)
        sub(/^[[:space:]]src="/, "", m)
        sub(/"$/, "", m)
        if (m == "") print "__EMPTY_SRC__"
        else print m
      } else if (match(t, /[[:space:]]src='\''[^'\'']*'\''/)) {
        m = substr(t, RSTART, RLENGTH)
        sub(/^[[:space:]]src='\''/, "", m)
        sub(/'\''$/, "", m)
        if (m == "") print "__EMPTY_SRC__"
        else print m
      } else if (emit_missing == "true") {
        print "__MISSING_SRC__"
      }
    }
  ' "${html_file}"
}

# Validate extracted Post Payload invariants before network-side effects.
blogger_payload_validate_post_payload() {
  local -r payload_file="$1"
  local -r allow_relative_images="$2"
  local -r max_payload_bytes="$3"
  local byte_size
  local script_srcs
  local img_srcs
  local src

  if [[ ! -s "${payload_file}" ]] || ! grep -q '[^[:space:]]' "${payload_file}"; then
    log_error "Extracted Post Payload is empty after stripping wrappers."
    return 1
  fi

  byte_size="$(wc -c <"${payload_file}" | tr -d '[:space:]')"
  if ((byte_size > max_payload_bytes)); then
    log_error "Post Payload (${byte_size} bytes) exceeds ${max_payload_bytes}-byte limit."
    return 1
  fi

  script_srcs="$(blogger_payload_extract_tag_srcs "${payload_file}" "script" "false")"
  if [[ -n "${script_srcs}" ]]; then
    while IFS= read -r src; do
      if [[ "${src}" == "__EMPTY_SRC__" ]]; then
        log_error "<script> tag in Post Payload has an empty src attribute."
        return 1
      elif [[ "${src}" != https://* ]]; then
        log_error "Non-HTTPS <script src> in Post Payload: ${src}"
        return 1
      fi
    done <<<"${script_srcs}"
  fi

  img_srcs="$(blogger_payload_extract_tag_srcs "${payload_file}" "img" "true")"
  if [[ -n "${img_srcs}" ]]; then
    while IFS= read -r src; do
      if [[ "${src}" == "__MISSING_SRC__" || "${src}" == "__EMPTY_SRC__" || -z "${src}" ]]; then
        log_error "<img> tag in Post Payload is missing a src attribute."
        return 1
      elif [[ "${src}" == https://* || "${src}" == data:image/* ]]; then
        continue
      elif [[ "${allow_relative_images}" == "true" &&
        "${src}" =~ ^images/[^/]+$ &&
        "${src}" != *".."* ]]; then
        continue
      else
        log_error "Disallowed <img src> in Post Payload: ${src}"
        return 1
      fi
    done <<<"${img_srcs}"
  fi
}

# Build JSON post body from extracted payload HTML.
blogger_payload_build_json() {
  local -r title="$1"
  local -r labels_csv="$2"
  local -r payload_html_file="$3"
  local -r payload_json_file="$4"

  jq -n \
    --arg title "${title}" \
    --arg labels_csv "${labels_csv}" \
    --rawfile content "${payload_html_file}" \
    '{
      title: $title,
      content: $content,
      labels: (
        $labels_csv
        | split(",")
        | map(gsub("^\\s+|\\s+$"; ""))
        | map(select(length > 0))
      )
    }' >"${payload_json_file}"
}

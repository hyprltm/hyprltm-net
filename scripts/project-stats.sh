#!/usr/bin/env bash
# =============================================================================
#                         PROJECT STATISTICS ASSETS
# =============================================================================
#
# Rebuild the light and dark star-chart assets from GitHub's stargazers API. The weekly workflow commits only those assets; manual runs need a read-only GITHUB_TOKEN.
#
# Environment:
#   GITHUB_TOKEN        required by this script to authenticate requests and
#                       raise the API rate limit; read-only public access is
#                       enough (a classic token without scopes)
#   GITHUB_REPOSITORY   optional, defaults to hyprltm/hyprltm-net
#   GITHUB_API_URL      optional, defaults to https://api.github.com

set -euo pipefail

# Month names are English and the output must not depend on the caller's locale.
export LC_ALL=C

repository="${GITHUB_REPOSITORY:-hyprltm/hyprltm-net}"
api_url="${GITHUB_API_URL:-https://api.github.com}"
assets_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../assets" && pwd)"

for tool in curl jq date; do
    if ! command -v "$tool" > /dev/null 2>&1; then
        printf 'project-stats: %s is required\n' "$tool" >&2
        exit 1
    fi
done

if [ -z "${GITHUB_TOKEN:-}" ]; then
    printf 'project-stats: GITHUB_TOKEN is required by this script to authenticate requests\n' >&2
    exit 1
fi

# Both variants share one family, so the palette is the only difference between
# the two files.
font_family="system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif"

# The series render_chart draws: one entry per month, from the month the
# repository was created to the month of the newest star.
months=()
totals=()

# Usage: svg_text <x> <y> <size> <anchor> <color> <content>
svg_text() {
    printf '  <text x="%s" y="%s" font-family="%s" font-size="%s" text-anchor="%s" fill="%s">%s</text>\n' \
        "$1" "$2" "$font_family" "$3" "$4" "$5" "$6"
}

# Usage: month_label <YYYY-MM> <strftime format>
month_label() {
    date --date="$1-01" "+$2"
}

# curl reads the request headers from standard input, keeping the token out of
# its command-line arguments and avoiding a credential file. Pinning the API
# version keeps the response shape stable until the version is retired.
# Usage: api_get <path> [accept media type]
api_get() {
    local path="$1" accept="${2:-application/vnd.github+json}"
    curl --fail --silent --show-error --location --max-time 30 --retry 2 \
        --config - "${api_url}${path}" <<EOF
header = "Accept: ${accept}"
header = "Authorization: Bearer ${GITHUB_TOKEN}"
header = "X-GitHub-Api-Version: 2022-11-28"
EOF
}

# The star media type adds starred_at to every entry, which is the only way to
# rebuild the curve rather than read the current count. Paging stops at the
# first short page instead of following Link headers.
#
# Every failure is an explicit return: this function runs inside a command
# substitution, where a failing assignment would otherwise leave the loop
# turning a rejected request into page after page of the same error.
collect_star_months() {
    local page=1 body page_length
    while :; do
        if ! body=$(api_get "/repos/${repository}/stargazers?per_page=100&page=${page}" \
            "application/vnd.github.star+json"); then
            printf 'project-stats: the stargazers request failed on page %s\n' "$page" >&2
            return 1
        fi
        if ! page_length=$(printf '%s' "$body" | jq 'length'); then
            printf 'project-stats: page %s is not a JSON array\n' "$page" >&2
            return 1
        fi
        case "$page_length" in
            ''|*[!0-9]*)
                printf 'project-stats: page %s returned no list length\n' "$page" >&2
                return 1
                ;;
        esac
        printf '%s' "$body" | jq --raw-output '.[].starred_at[0:7]'
        if [ "$page_length" -lt 100 ]; then
            break
        fi
        if [ "$page" -ge 200 ]; then
            printf 'project-stats: still full at page %s, refusing to page further\n' "$page" >&2
            return 1
        fi
        page=$(( page + 1 ))
    done
}

# Four gridlines read cleanly only when the ceiling is a multiple of four, so
# pick a 1/2/5 step above one quarter of the tallest value and multiply back.
# Usage: nice_max_value <count>
nice_max_value() {
    local value="$1"
    if (( value < 1 )); then
        printf '4'
        return
    fi

    local quarter=$(( (value + 3) / 4 ))
    local magnitude=1
    while (( quarter / magnitude >= 10 )); do
        magnitude=$(( magnitude * 10 ))
    done

    local candidate
    for candidate in "$magnitude" $(( magnitude * 2 )) $(( magnitude * 5 )) $(( magnitude * 10 )); do
        if (( candidate >= quarter )); then
            printf '%s' $(( candidate * 4 ))
            return
        fi
    done
    printf '%s' $(( magnitude * 40 ))
}

# Usage: render_chart <light|dark> <destination>
render_chart() {
    local variant="$1" destination="$2"
    local line_color area_opacity muted_color text_color grid_color
    case "$variant" in
        light)
            line_color="#6f42c1"
            area_opacity="0.14"
            muted_color="#57606a"
            text_color="#1f2328"
            grid_color="#d8dee4"
            ;;
        dark)
            line_color="#bd93f9"
            area_opacity="0.20"
            muted_color="#8b949e"
            text_color="#e6edf3"
            grid_color="#30363d"
            ;;
        *)
            printf 'project-stats: unknown variant %s\n' "$variant" >&2
            exit 1
            ;;
    esac

    local width=800 height=260 pad_left=56 pad_right=24 pad_top=84 pad_bottom=34
    local plot_width=$(( width - pad_left - pad_right ))
    local plot_height=$(( height - pad_top - pad_bottom ))
    local baseline=$(( pad_top + plot_height ))
    local count=${#months[@]}
    local total=${totals[count - 1]}
    local max_value
    max_value=$(nice_max_value "$total")

    local index
    local -a xs=() ys=()
    if (( count == 1 )); then
        xs[0]=$(( pad_left + plot_width / 2 ))
    else
        for (( index = 0; index < count; index++ )); do
            xs[index]=$(( pad_left + index * plot_width / (count - 1) ))
        done
    fi
    for (( index = 0; index < count; index++ )); do
        ys[index]=$(( baseline - totals[index] * plot_height / max_value ))
    done

    local points="" area_path="M ${xs[0]} ${baseline}"
    for (( index = 0; index < count; index++ )); do
        points+="${xs[index]},${ys[index]} "
        area_path+=" L ${xs[index]} ${ys[index]}"
    done
    area_path+=" L ${xs[count - 1]} ${baseline} Z"

    local headline="${total} stars"
    if (( total == 1 )); then
        headline="1 star"
    fi
    local subtitle first_label last_label value y
    subtitle="since $(month_label "${months[0]}" '%B %Y')"
    first_label=$(month_label "${months[0]}" '%b %Y')
    last_label=$(month_label "${months[count - 1]}" '%b %Y')

    # The chart is written beside the destination and moved into place, so a
    # failed run cannot leave a half-written file for the workflow to commit.
    local temporary="${destination}.tmp"
    {
        printf '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="%s" viewBox="0 0 %s %s" role="img" aria-labelledby="chart-title">\n' \
            "$width" "$height" "$width" "$height"
        printf '  <title id="chart-title">%s, %s %s</title>\n' "$repository" "$headline" "$subtitle"
        svg_text "$pad_left" 40 22 start "$text_color" "$headline"
        svg_text "$pad_left" 60 12 start "$muted_color" "$subtitle"
        for (( index = 0; index <= 4; index++ )); do
            value=$(( max_value * index / 4 ))
            y=$(( baseline - value * plot_height / max_value ))
            printf '  <line x1="%s" y1="%s" x2="%s" y2="%s" stroke="%s" stroke-width="1"/>\n' \
                "$pad_left" "$y" "$(( width - pad_right ))" "$y" "$grid_color"
            svg_text "$(( pad_left - 10 ))" "$(( y + 4 ))" 10 end "$muted_color" "$value"
        done
        printf '  <path d="%s" fill="%s" fill-opacity="%s"/>\n' "$area_path" "$line_color" "$area_opacity"
        printf '  <polyline points="%s" fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>\n' \
            "$points" "$line_color"
        printf '  <circle cx="%s" cy="%s" r="4" fill="%s"/>\n' \
            "${xs[count - 1]}" "${ys[count - 1]}" "$line_color"
        svg_text "$pad_left" "$(( height - 12 ))" 11 start "$muted_color" "$first_label"
        svg_text "$(( width - pad_right ))" "$(( height - 12 ))" 11 end "$muted_color" "$last_label"
        printf '</svg>\n'
    } > "$temporary"
    mv -- "$temporary" "$destination"
}

printf 'project-stats: reading %s\n' "$repository" >&2
if ! repository_json=$(api_get "/repos/${repository}"); then
    printf 'project-stats: could not read %s, nothing was written\n' "$repository" >&2
    exit 1
fi
created_month=$(printf '%s' "$repository_json" | jq --raw-output '.created_at[0:7]')
if [[ ! "$created_month" =~ ^[0-9]{4}-[0-9]{2}$ ]]; then
    printf 'project-stats: the repository response has no usable created_at\n' >&2
    exit 1
fi

printf 'project-stats: paging through the stargazers\n' >&2
if ! star_months=$(collect_star_months); then
    printf 'project-stats: could not collect the stars, nothing was written\n' >&2
    exit 1
fi

declare -A stars_per_month=()
while IFS= read -r month; do
    [[ "$month" =~ ^[0-9]{4}-[0-9]{2}$ ]] || continue
    stars_per_month["$month"]=$(( ${stars_per_month["$month"]:-0} + 1 ))
done <<< "$star_months"

last_month="$created_month"
if (( ${#stars_per_month[@]} > 0 )); then
    for month in "${!stars_per_month[@]}"; do
        if [[ "$month" > "$last_month" ]]; then
            last_month="$month"
        fi
    done
fi

total=0
month="$created_month"
while :; do
    total=$(( total + ${stars_per_month["$month"]:-0} ))
    months+=("$month")
    totals+=("$total")
    if [[ "$month" == "$last_month" ]]; then
        break
    fi
    month=$(date --date="${month}-01 +1 month" +%Y-%m)
done

printf 'project-stats: %s stars across %s months\n' "$total" "${#months[@]}" >&2
render_chart light "${assets_dir}/project-stats.svg"
render_chart dark "${assets_dir}/project-stats-dark.svg"
printf 'project-stats: wrote project-stats.svg and project-stats-dark.svg to %s\n' "$assets_dir" >&2

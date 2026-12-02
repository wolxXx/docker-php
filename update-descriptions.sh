#!/bin/bash
#
# Sets the short description and the overview (full description) of every
# wolxxxy/php<dir> repository on Docker Hub, derived from the variant
# directories in this repository.
#
# Usage: ./update-descriptions.sh [--dry-run] [DIR...]
#   --dry-run   Only print what would be set, do not call the Docker Hub API.
#   DIR...      Only update these variant directories (e.g. 84 84-node22).
#               Default: all variant directories.
#
# Requires a Docker Hub personal access token with scope "Read, Write, Delete"
# in .dockerhub_token (format: "username:token" or just the token, in which
# case the username defaults to the namespace "wolxxxy").

set -e
set -o pipefail

HERE=$(dirname "$(readlink -f "$0")")
cd "$HERE" || exit 1

NAMESPACE="wolxxxy"
# node version of wolxxxy/phpbase:latest (see build.sh: Dockerfile-Node26 is tagged as phpbase:latest)
DEFAULT_NODE=$(sed -n 's/.*-t "wolxxxy\/phpbase-node\([0-9]*\):latest" -t "wolxxxy\/phpbase:latest".*/\1/p' build.sh)

DRY_RUN=0
DIRS=()
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) DIRS+=("${arg%/}") ;;
    esac
done
if [ ${#DIRS[@]} -eq 0 ]; then
    mapfile -t DIRS < <(find . -mindepth 1 -maxdepth 1 -type d -regex './[0-9][0-9].*' -printf "%f\n" | sort)
fi

# ---------------------------------------------------------------- texts

describe() {
    # sets: PHP_VER NODE_VER XDEBUG CRON SHORT FULL
    local dir="$1" df="$1/Dockerfile"
    PHP_VER="${dir:0:1}.${dir:1:1}"
    CRON=0; NODE_VER=""; XDEBUG=0
    case "$dir" in *-cron) CRON=1 ;; esac
    if [ "$CRON" = "0" ]; then
        NODE_VER=$(sed -n 's/^FROM wolxxxy\/phpbase-node\([0-9]*\):.*/\1/p' "$df")
        [ -z "$NODE_VER" ] && NODE_VER="$DEFAULT_NODE"
        # only count xdebug if it is really installed (not commented out)
        grep -Eq '^[[:space:]]+php\$phpVersion-xdebug' "$df" && XDEBUG=1
    fi

    local tag_example="$NAMESPACE/php$dir:latest"
    if [ "$CRON" = "1" ]; then
        SHORT="PHP $PHP_VER CLI · supercronic cron runner — dev only / nur für Entwicklung"
        FULL="# $NAMESPACE/php$dir

**PHP $PHP_VER CLI with [supercronic](https://github.com/aptible/supercronic) for running cron jobs.**

> ⚠️ These images are intended for development purposes only and are not suitable for production use.
>
> ⚠️ Die Images sind nur für Entwicklungszwecke bestimmt und nicht für den produktiven Einsatz geeignet.

## English

Based on the official \`php:$PHP_VER-cli\` image. Includes the extensions intl, mysqli, pdo_mysql and zip,
plus mariadb-client. The container runs \`supercronic /app/crontab\` – mount your crontab to \`/app/crontab\`.

\`\`\`yaml
services:
  cron:
    image: $tag_example
    volumes:
      - ./crontab:/app/crontab:ro
      - ./:/var/www
\`\`\`

## Deutsch

Basiert auf dem offiziellen Image \`php:$PHP_VER-cli\`. Enthält die Extensions intl, mysqli, pdo_mysql und zip
sowie mariadb-client. Der Container startet \`supercronic /app/crontab\` – die eigene Crontab einfach nach
\`/app/crontab\` mounten.
"
    else
        local xd_en xd_de xd_short
        if [ "$XDEBUG" = "1" ]; then
            xd_short="Xdebug"; xd_en="with Xdebug"; xd_de="mit Xdebug"
        else
            xd_short="no Xdebug"; xd_en="without Xdebug"; xd_de="ohne Xdebug"
        fi
        SHORT="PHP $PHP_VER · Node $NODE_VER · Apache · $xd_short — dev only / nur für Entwicklung"
        local exts
        exts=$(grep -E '^[[:space:]]+php\$phpVersion-[a-z0-9]+' "$df" | sed 's/.*php\$phpVersion-\([a-z0-9]*\).*/\1/' | grep -vxE 'cli|common|dev' | paste -sd ' ' | sed 's/ /, /g')
        FULL="# $NAMESPACE/php$dir

**PHP $PHP_VER + Apache + Node.js $NODE_VER + Composer, $xd_en.**

> ⚠️ These images are intended for development purposes only and are not suitable for production use.
>
> ⚠️ Die Images sind nur für Entwicklungszwecke bestimmt und nicht für den produktiven Einsatz geeignet.

## English

Ubuntu-based image with PHP $PHP_VER from [ondrej's PPA](https://deb.sury.org/), Apache (mod_php, mod_rewrite,
mod_headers), Node.js $NODE_VER, Composer, mysql-client and the usual CLI tools. Document root is \`/var/www\`.

PHP extensions: $exts

\`\`\`yaml
services:
  web:
    image: $tag_example
    ports:
      - \"8080:80\"
    volumes:
      - ./:/var/www
\`\`\`

## Deutsch

Ubuntu-basiertes Image mit PHP $PHP_VER aus [Ondřejs PPA](https://deb.sury.org/), Apache (mod_php, mod_rewrite,
mod_headers), Node.js $NODE_VER, Composer, mysql-client und den üblichen CLI-Tools. Document Root ist \`/var/www\`.

PHP-Extensions: $exts
"
    fi
    FULL+="
## Variants / Varianten

- \`$NAMESPACE/phpXY\` – Node $DEFAULT_NODE, Xdebug
- \`$NAMESPACE/phpXY-nodeNN\` – Node NN, Xdebug
- \`$NAMESPACE/phpXY-nodeNN-noxdebug\` / \`$NAMESPACE/phpXY-noxdebug\` – without / ohne Xdebug
- \`$NAMESPACE/phpXY-cron\` – PHP CLI + supercronic

Source / Quellcode: https://github.com/wolxXx/docker-php
"
    if [ ${#SHORT} -gt 100 ]; then
        echo "ERROR: short description for $dir longer than 100 chars: $SHORT" >&2
        exit 1
    fi
}

# ---------------------------------------------------------------- api

if [ "$DRY_RUN" = "0" ]; then
    TOKEN_FILE="$HERE/.dockerhub_token"
    if [ ! -f "$TOKEN_FILE" ]; then
        echo "ERROR: Docker Hub token file not found at $TOKEN_FILE" >&2
        echo "Create a personal access token with scope 'Read, Write, Delete' and store it, e.g.:" >&2
        echo "  echo '$NAMESPACE:dckr_pat_xxx' > $TOKEN_FILE && chmod 600 $TOKEN_FILE" >&2
        exit 1
    fi
    RAW=$(tr -d ' \t\r\n' < "$TOKEN_FILE")
    if [[ "$RAW" == *:* ]]; then HUB_USER="${RAW%%:*}"; HUB_PAT="${RAW#*:}"; else HUB_USER="$NAMESPACE"; HUB_PAT="$RAW"; fi

    JWT=$(jq -n --arg u "$HUB_USER" --arg p "$HUB_PAT" '{username:$u, password:$p}' \
        | curl -fsS -H "Content-Type: application/json" -d @- https://hub.docker.com/v2/users/login \
        | jq -r .token)
    if [ -z "$JWT" ] || [ "$JWT" = "null" ]; then
        echo "ERROR: Docker Hub login failed." >&2
        exit 1
    fi
fi

FAILED=0
for dir in "${DIRS[@]}"; do
    if [ ! -f "$dir/Dockerfile" ]; then
        echo "skip $dir (no Dockerfile)" >&2
        continue
    fi
    describe "$dir"
    repo="php$dir"
    if [ "$DRY_RUN" = "1" ]; then
        printf '%-28s %s\n' "$repo" "$SHORT"
        continue
    fi
    code=$(jq -n --arg d "$SHORT" --arg f "$FULL" '{description:$d, full_description:$f}' \
        | curl -sS -o /dev/null -w '%{http_code}' -X PATCH \
            -H "Authorization: JWT $JWT" -H "Content-Type: application/json" \
            -d @- "https://hub.docker.com/v2/repositories/$NAMESPACE/$repo/")
    if [ "$code" = "200" ]; then
        echo "updated $NAMESPACE/$repo"
    else
        echo "FAILED  $NAMESPACE/$repo (HTTP $code)" >&2
        FAILED=1
    fi
done

exit $FAILED

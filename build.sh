#!/bin/bash

set -e
set -o errexit
set -o pipefail

HERE=$(dirname $(readlink -f $0));
cd "$HERE" || exit 1;

usage() {
    cat <<'EOF'
Usage: ./build.sh [OPTIONS]

Builds all Docker images defined in this repository and (by default) pushes
them to Docker Hub under the "wolxxxy/" namespace.

The script performs three stages:
  1. Builds the shared base image from Dockerfile-Base
     (tagged wolxxxy/base:1.0 and wolxxxy/base:latest).
  2. Builds all Node.js base images (Dockerfile-Node20..Node27) in parallel
     (tagged wolxxxy/phpbase-nodeNN:1.0 / :latest; Node26 is additionally
     tagged as wolxxxy/phpbase:latest, which is the default PHP base).
  3. Iterates over every top-level PHP variant directory (e.g. 85, 85-noxdebug,
     85-cron, 85-node24, ...) and builds wolxxxy/php<dir>:<VERSION> and
     wolxxxy/php<dir>:latest, running builds in parallel (see --parallel).
     The <VERSION> tag is read from the first line of each Dockerfile
     (format: "#VERSION=x.y.z").

Options:
  --no-push         Build all images locally but do NOT run "docker push".
                    Useful for local testing before publishing to Docker Hub.
                    Note: the base and node-base images (stages 1 and 2) are
                    never pushed by this script regardless of this flag.
  --parallel <N>    Number of PHP variant builds to run in parallel in stage 3.
                    Must be a positive integer. Default: 20.
  --version <X.Y>   Only build the variants of the given PHP version in stage 3
                    (e.g. 8.4 builds 84, 84-cron, 84-noxdebug, 84-node24, ...).
                    Also accepted without the dot (84). Stages 1 and 2 still run.
  -h, --help        Show this help message and exit.

After pushing, the Docker Hub short descriptions and overviews of the built
repositories are updated via ./update-descriptions.sh (needs .dockerhub_token).

Examples:
  ./build.sh                        Build everything and push to Docker Hub.
  ./build.sh --no-push              Build everything locally without pushing.
  ./build.sh --parallel 8           Limit stage-3 concurrency to 8 builds.
  ./build.sh --no-push --parallel 4 Local test build with 4 parallel jobs.
  ./build.sh --version=8.4          Build and push only the PHP 8.4 variants.

Requirements:
  - A working Docker daemon.
  - For pushes: prior "docker login" against Docker Hub with write access
    to the wolxxxy/* repositories.
EOF
}

PUSH=1
PARALLEL=20
PHP_VERSION=""
set_php_version() {
    if ! echo "$1" | grep -Eq '^[0-9]\.?[0-9]$'; then
        echo "Option --version requires a PHP version like 8.4 (or 84)." >&2
        exit 1
    fi
    PHP_VERSION="${1/./}"
    if [ ! -d "$HERE/$PHP_VERSION" ]; then
        echo "No build directory found for PHP version $1 ($HERE/$PHP_VERSION)." >&2
        exit 1
    fi
}
while [ $# -gt 0 ]; do
    case "$1" in
        --no-push) PUSH=0; shift ;;
        --parallel)
            if [ -z "${2:-}" ] || ! echo "$2" | grep -Eq '^[1-9][0-9]*$'; then
                echo "Option --parallel requires a positive integer argument." >&2
                exit 1
            fi
            PARALLEL="$2"; shift 2 ;;
        --parallel=*)
            val="${1#*=}"
            if ! echo "$val" | grep -Eq '^[1-9][0-9]*$'; then
                echo "Option --parallel requires a positive integer argument." >&2
                exit 1
            fi
            PARALLEL="$val"; shift ;;
        --version)
            if [ -z "${2:-}" ]; then
                echo "Option --version requires a PHP version like 8.4 (or 84)." >&2
                exit 1
            fi
            set_php_version "$2"; shift 2 ;;
        --version=*) set_php_version "${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "Unknown option: $1" >&2
            echo "Run './build.sh --help' for usage." >&2
            exit 1
            ;;
    esac
done
export PUSH

#fetch shared assets once
mkdir -p assets
echo "Fetching shared assets..."

# Load GitHub token from project root (not committed) to authenticate GitHub API
# requests and avoid the low unauthenticated rate limit (429 Too Many Requests).
GITHUB_TOKEN_FILE="$HERE/.github_token"
if [ ! -f "$GITHUB_TOKEN_FILE" ]; then
    echo "ERROR: GitHub token file not found at $GITHUB_TOKEN_FILE" >&2
    echo "Create it with a personal access token (contents:read scope), e.g.:" >&2
    echo "  echo 'ghp_xxx...' > $GITHUB_TOKEN_FILE && chmod 600 $GITHUB_TOKEN_FILE" >&2
    exit 1
fi
GITHUB_TOKEN=$(tr -d ' \t\r\n' < "$GITHUB_TOKEN_FILE")
if [ -z "$GITHUB_TOKEN" ]; then
    echo "ERROR: GitHub token file $GITHUB_TOKEN_FILE is empty." >&2
    exit 1
fi

fetch_github() {
    # $1 = dest path, $2 = repo (owner/name), $3 = path in repo, $4 = branch/ref
    curl -fsSL \
        -H "Authorization: Bearer $GITHUB_TOKEN" \
        -H "Accept: application/vnd.github.raw" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        -o "$1" \
        "https://api.github.com/repos/$2/contents/$3?ref=$4"
}

fetch_github assets/composer_auto_complete.sh wolxXx/toolz composer_auto_complete.sh main
fetch_github assets/fixPHP.sh                 wolxXx/toolz fixPHP.sh                 main
wget -q -O assets/composer.phar     https://getcomposer.org/download/latest-stable/composer.phar
wget -q -O assets/composer-2.2.phar https://getcomposer.org/download/latest-2.2.x/composer.phar
chmod +x assets/fixPHP.sh assets/composer.phar assets/composer-2.2.phar

#build base
docker build --no-cache --compress -t "wolxxxy/base:1.0" -t "wolxxxy/base:latest" -f Dockerfile-Base .

#build node versions in parallel mode
docker build --no-cache --compress -t "wolxxxy/phpbase-node20:1.0" -t "wolxxxy/phpbase-node20:latest" -f Dockerfile-Node20 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node21:1.0" -t "wolxxxy/phpbase-node21:latest" -f Dockerfile-Node21 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node22:1.0" -t "wolxxxy/phpbase-node22:latest" -f Dockerfile-Node22 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node23:1.0" -t "wolxxxy/phpbase-node23:latest" -f Dockerfile-Node23 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node24:1.0" -t "wolxxxy/phpbase-node24:latest" -f Dockerfile-Node24 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node25:1.0" -t "wolxxxy/phpbase-node25:latest" -f Dockerfile-Node25 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node26:1.0" -t "wolxxxy/phpbase-node26:latest" -t "wolxxxy/phpbase:latest" -f Dockerfile-Node26 . &
docker build --no-cache --compress -t "wolxxxy/phpbase-node27:1.0" -t "wolxxxy/phpbase-node27:latest" -f Dockerfile-Node27 . &

#wait for node versions ready
wait

build(){
   cd "$HERE" || exit 1;

   echo "Processing $1..."

   VERSION=$(head -n 1 "$1/Dockerfile" | cut -d '=' -f2)
   echo "Version found in $VERSION"

   docker build --no-cache --compress -t "wolxxxy/php$1:$VERSION" -t "wolxxxy/php$1:latest" -f "$1/Dockerfile" .
   if [ "$PUSH" = "1" ]; then
       docker push "wolxxxy/php$1:$VERSION"
       docker push "wolxxxy/php$1:latest"
   else
       echo "Skipping docker push for $1 (--no-push)"
   fi

   echo "$1 completed.";
}
export -f build

if [ -n "$PHP_VERSION" ]; then
    echo "Building only PHP $PHP_VERSION variants..."
    find . -mindepth 1 -maxdepth 1 -type d \( -name "$PHP_VERSION" -o -name "$PHP_VERSION-*" \) -printf "%f\n" | xargs -P "$PARALLEL" -I {} bash -c 'build "{}"'
else
    find . -maxdepth 1 -type d -not -name ".*" -printf "%f\n" | xargs -P "$PARALLEL" -I {} bash -c 'build "{}"'
fi

#update docker hub descriptions of the pushed repositories
if [ "$PUSH" = "1" ]; then
    if [ -n "$PHP_VERSION" ]; then
        ./update-descriptions.sh "$PHP_VERSION" "$PHP_VERSION"-* || echo "WARNING: updating Docker Hub descriptions failed." >&2
    else
        ./update-descriptions.sh || echo "WARNING: updating Docker Hub descriptions failed." >&2
    fi
fi

exit 0;
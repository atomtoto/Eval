#!/bin/sh
# Xcode Cloud runs this once it has cloned the repository. GitHub's TestFlight and Release workflows
# start each build with a temporary tag, ci/v<version>/<run>: the app gets the version it names and
# Xcode Cloud's build number, in this clone only.
# See https://github.com/atomtoto/Atom-Shared#releases
set -eu

case "${CI_TAG:-}" in
    ci/v*/*) ;;
    *)
        echo "Not started by GitHub (${CI_TAG:-no tag}): the project keeps its version."
        exit 0
        ;;
esac
version="${CI_TAG#ci/v}"
version="${version%%/*}"
printf '%s\n' "$version" | grep -Eq '^[0-9]+(\.[0-9]+){1,2}$' || {
    echo "error: $CI_TAG names no version such as 1.6." >&2
    exit 1
}
build="${CI_BUILD_NUMBER:?Xcode Cloud sets CI_BUILD_NUMBER}"

project="$(cd "$(dirname "$0")/.." && pwd)/Eval.xcodeproj/project.pbxproj"
perl -pi -e "s/(MARKETING_VERSION = )[^;]+;/\${1}$version;/g; s/(CURRENT_PROJECT_VERSION = )[^;]+;/\${1}$build;/g" "$project"
if grep -E '(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = ' "$project" |
    grep -vqE "MARKETING_VERSION = $version;|CURRENT_PROJECT_VERSION = $build;"; then
    echo "error: the project still carries another version or build number." >&2
    exit 1
fi
echo "Building version $version ($build)."

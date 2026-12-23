# The editions' names, bundle IDs and icons, for the build scripts: read from Sources/TinySAKit/Edition.swift, the one place
# that has them. Sourced from the repository's root:
#   edition <download|store> <name|bundleIdentifier|icon>
edition() {
  local found
  found=$(awk -v what="public var $2: String" -v which="case .$1:" '
    index($0, what) { on = 1; next }
    on && index($0, which) { split($0, parts, "\""); print parts[2]; exit }' Sources/TinySAKit/Edition.swift)
  [[ -n "$found" ]] || { echo "Sources/TinySAKit/Edition.swift has no $2 for $1" >&2; return 1; }
  echo "$found"
}

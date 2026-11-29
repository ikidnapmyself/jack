#!/usr/bin/env bats

load test_helper

NOTES="$BATS_TEST_DIRNAME/../scripts/release-notes.sh"

@test "CHANGELOG has a section for the current version" {
  version="$("$JACK" --version | cut -d' ' -f2)"
  run "$NOTES" "$version"
  [ "$status" -eq 0 ]
  [ -n "$output" ]
}

@test "release notes stop at the next version and skip the heading" {
  CHANGELOG="$BATS_TEST_TMPDIR/CHANGELOG.md"
  printf '# Changelog\n\n## [0.2.0] - 2026-12-01\n\n- new\n\n## [0.1.0] - 2026-11-01\n\n- old\n' > "$CHANGELOG"
  CHANGELOG="$CHANGELOG" run "$NOTES" --release 0.2.0
  [ "$status" -eq 0 ]
  [ "$output" = "- new" ]
}

@test "release notes refuse an Unreleased section with --release" {
  CHANGELOG="$BATS_TEST_TMPDIR/CHANGELOG.md"
  printf '## [0.2.0] - Unreleased\n\n- new\n' > "$CHANGELOG"
  CHANGELOG="$CHANGELOG" run "$NOTES" --release 0.2.0
  [ "$status" -eq 1 ]
  [[ "$output" == *"still Unreleased"* ]] || false
  CHANGELOG="$CHANGELOG" run "$NOTES" 0.2.0
  [ "$status" -eq 0 ]
}

@test "release notes fail for a missing version" {
  run "$NOTES" 9.9.9
  [ "$status" -eq 1 ]
}

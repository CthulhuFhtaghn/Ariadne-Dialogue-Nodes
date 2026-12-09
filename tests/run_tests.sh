#!/usr/bin/env bash
# Runs the addon's tests in a throwaway Godot project.
# Usage: tests/run_tests.sh [path-to-godot] [test_name ...]
# EditorPlugin tests run inside a headless editor; SceneTree tests run with -s.
set -u
ADDON_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${1:-godot}"
shift || true
PROJECT="$(mktemp -d)"
trap 'rm -rf "$PROJECT"' EXIT

mkdir -p "$PROJECT/addons/ariadne_dialogue_nodes"
(cd "$ADDON_DIR" && tar cf - --exclude=.git .) | (cd "$PROJECT/addons/ariadne_dialogue_nodes" && tar xf -)
printf 'config_version=5\n[application]\nconfig/name="Ariadne tests"\n' > "$PROJECT/project.godot"
# Import once so class_name scripts are registered.
timeout 300 "$GODOT" --headless --editor --quit --path "$PROJECT" >/dev/null 2>&1
timeout 300 "$GODOT" --headless --import --path "$PROJECT" >/dev/null 2>&1

tests=("$@")
if [ ${#tests[@]} -eq 0 ]; then
  tests=($(cd "$ADDON_DIR/tests" && ls *_test.gd | sed 's/\.gd$//'))
fi

failed=0
for test in "${tests[@]}"; do
  script="$PROJECT/addons/ariadne_dialogue_nodes/tests/$test.gd"
  if head -3 "$script" | grep -q 'extends EditorPlugin'; then
    mkdir -p "$PROJECT/addons/zz_test_runner"
    printf '[plugin]\nname="Test runner"\ndescription=""\nauthor=""\nversion="1"\nscript="../ariadne_dialogue_nodes/tests/%s.gd"\n' "$test" > "$PROJECT/addons/zz_test_runner/plugin.cfg"
    printf 'config_version=5\n[application]\nconfig/name="Ariadne tests"\n[editor_plugins]\nenabled=PackedStringArray("res://addons/ariadne_dialogue_nodes/plugin.cfg", "res://addons/zz_test_runner/plugin.cfg")\n' > "$PROJECT/project.godot"
    output=$(ARIADNE_TEST_EXIT=1 timeout 180 "$GODOT" --headless --editor --path "$PROJECT" 2>&1)
  else
    printf 'config_version=5\n[application]\nconfig/name="Ariadne tests"\n' > "$PROJECT/project.godot"
    output=$(timeout 120 "$GODOT" --headless --editor --path "$PROJECT" -s "res://addons/ariadne_dialogue_nodes/tests/$test.gd" 2>&1)
  fi
  if echo "$output" | grep -q 'PASSED' && ! echo "$output" | grep -q 'Assertion failed'; then
    echo "PASS $test"
  else
    echo "FAIL $test"
    echo "$output" | grep -E -A2 'SCRIPT ERROR|Assertion|FAIL' | head -20
    failed=$((failed + 1))
  fi
done

echo "$failed failed of ${#tests[@]}"
[ "$failed" -eq 0 ]

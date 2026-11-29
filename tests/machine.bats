#!/usr/bin/env bats

load test_helper

meta() {
  "$JACK" __meta | jq -c "$1"
}

@test "__meta emits valid JSON with the version" {
  run meta '.version'
  [ "$status" -eq 0 ]
  [ "$output" = "\"$("$JACK" --version | cut -d' ' -f2)\"" ]
}

@test "__meta lists the same themes as completion" {
  expected="$("$JACK" __complete "" | grep -v '^help$' | sort | tr '\n' ' ')"
  actual="$("$JACK" __meta | jq -r '.themes[].name' | sort | tr '\n' ' ')"
  [ "$actual" = "$expected" ]
}

@test "__meta hides OS-specific themes on other systems" {
  run bash -c "JACK_UNAME=Linux '$JACK' __meta | jq -r '.themes[].name'"
  [[ "$output" == *"ubuntu"* ]] || false
  [[ "$output" != *"mac"* ]]
}

@test "__meta parses required, optional and flag arguments" {
  [ "$(meta '.themes[] | select(.name=="port") | .actions[] | select(.name=="kill") | [.args, .confirm, .picker]')" = '[[{"name":"port","kind":"value","required":true}],true,true]' ]
  [ "$(meta '.themes[] | select(.name=="docker") | .actions[] | select(.name=="prune") | .args[0]')" = '{"name":"--volumes","kind":"flag","required":false}' ]
  [ "$(meta '.themes[] | select(.name=="cron") | .actions[] | select(.name=="logs") | [.args[].required]')" = '[false,false]' ]
}

@test "__meta action names use hyphens" {
  run meta '[.themes[].actions[].name | select(test("_"))] | length'
  [ "$output" = 0 ]
}

@test "__meta carries docs for every action" {
  run meta '[.themes[].actions[] | select(.doc == "")] | length'
  [ "$output" = 0 ]
}

@test "__pick rejects unknown pickers and bad names" {
  run "$JACK" __pick port nope
  [ "$status" -eq 2 ]
  run "$JACK" __pick ../lib port
  [ "$status" -eq 2 ]
  run "$JACK" __pick core x
  [ "$status" -eq 2 ]
}

@test "__pick lists listening ports for port kill" {
  port="$(free_port)"
  start_listener "$port"
  run "$JACK" __pick port kill
  stop_listener
  [ "$status" -eq 0 ]
  [[ "$output" == *"$port  "* ]] || false
}

@test "JACK_FORMAT=json turns cheat list into headings and tables" {
  run bash -c "JACK_FORMAT=json '$JACK' cheat list cron | jq -sc '[.[].block]'"
  [ "$output" = '["heading","table","row","row"]' ]
}

@test "JACK_FORMAT=json turns cheat explain into heading and text blocks" {
  run bash -c "JACK_FORMAT=json '$JACK' cheat explain port kill | jq -sc '[.[].block]'"
  [ "$output" = '["heading","text","text"]' ]
}

@test "json mode never emits ANSI colors" {
  run bash -c "JACK_FORMAT=json '$JACK' cheat list | grep -c \$'\\033'"
  [ "$output" = 0 ]
}

@test "text mode output is unchanged by the block helpers" {
  run "$JACK" cheat explain port kill
  [ "${lines[0]}" = "jack port kill <port> [-y]" ]
  [[ "${lines[1]}" == "  Kill whatever listens on a port"* ]] || false
  [[ "$output" != *'"block"'* ]]
}

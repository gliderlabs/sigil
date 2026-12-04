setup() {
  GOOS=$(go env GOOS)
  GOARCH=$(go env GOARCH)
  if [[ "$GOOS" == "darwin" ]]; then
    export SIGIL="${SIGIL:-build/${GOOS}/gliderlabs-sigil}"
  else
    export SIGIL="${SIGIL:-build/${GOOS}/gliderlabs-sigil-${GOARCH}}"
  fi
}

@test "POSIX variable substitution" {
  result=$(echo 'Hello, $name' | $SIGIL -p name=Jeff)
  [[ "$result" == "Hello, Jeff" ]]
}

@test "POSIX variable with default value" {
  result=$(echo 'Hello, ${name:-Jeff}' | $SIGIL -p)
  [[ "$result" == "Hello, Jeff" ]]
}

@test "POSIX variable check with value set" {
  result=$(echo 'Hello, ${name:?}' | $SIGIL -p name=Jeff)
  [[ "$result" == "Hello, Jeff" ]]
}

@test "POSIX variable check fails when unset" {
  run bash -c "echo 'Hello, \${name:?}' | $SIGIL -p"
  [[ "$status" -ne 0 ]]
}

@test "template variable substitution" {
  result=$(echo 'Hello, {{ $name }}' | $SIGIL name=Jeff)
  [[ "$result" == "Hello, Jeff" ]]
}

@test "range with stdin" {
  result=$(echo '${name} is{{ range seq ${count:-3} }} cool{{ end }}!' | $SIGIL -p name=Sigil)
  [[ "$result" == "Sigil is cool cool cool!" ]]
}

@test "range variable with stdin" {
  result=$(echo 'Sigil is{{ range $i := seq 3 }} cool{{ end }}!' | $SIGIL)
  [[ "$result" == "Sigil is cool cool cool!" ]]
}

@test "range variable inline with equals" {
  result=$($SIGIL -i='Sigil is{{ range $i := seq 3 }} cool{{ end }}!')
  [[ "$result" == "Sigil is cool cool cool!" ]]
}

@test "range variable inline without equals" {
  result=$($SIGIL -i 'Sigil is{{ range $i := seq 3 }} cool{{ end }}!')
  [[ "$result" == "Sigil is cool cool cool!" ]]
}

@test "capitalize function" {
  result=$(echo 'hello {{capitalize "jeff"}}' | $SIGIL)
  [[ "$result" == "hello Jeff" ]]
}

@test "exists returns true for relative path" {
  result=$(echo '{{exists "Makefile"}}' | $SIGIL)
  [[ "$result" == "true" ]]
}

@test "exists returns true for full path" {
  result=$(echo "{{exists \"$(pwd)/Makefile\"}}" | $SIGIL)
  [[ "$result" == "true" ]]
}

@test "exists returns false for missing relative path" {
  result=$(echo '{{exists "FileNotExist"}}' | $SIGIL)
  [[ "$result" == "false" ]]
}

@test "exists returns false for missing full path" {
  result=$(echo "{{exists \"$(pwd)/FileNotExist\"}}" | $SIGIL)
  [[ "$result" == "false" ]]
}

@test "literal text passthrough" {
  result=$(echo 'XXX' | $SIGIL)
  [[ "$result" == "XXX" ]]
}

@test "split and join pipeline" {
  result=$(echo 'one,two,three' | $SIGIL -i '{{ stdin | split "," | join ":" }}')
  [[ "$result" == "one:two:three" ]]
}

@test "splitkv and joinkv pipeline" {
  result=$(echo -n 'one:two,three:four' | $SIGIL -i '{{ stdin | split "," | splitkv ":" | joinkv "=" | join "," }}')
  [[ "$result" == "one=two,three=four" || "$result" == "three=four,one=two" ]]
}

@test "JSON parse and serialize" {
  result=$(echo '{"one": "two"}' | $SIGIL -i '{{ stdin | json | tojson }}')
  [[ "$result" == "{\"one\":\"two\"}" ]]
}

@test "JSON deep nested parse and serialize" {
  result=$(echo '{"foo": {"one": "two"}}' | $SIGIL -i '{{ stdin | json | tojson }}')
  [[ "$result" == '{"foo":{"one":"two"}}' ]]
}

@test "YAML parse and serialize" {
  yaml="$(echo -e "one: two\nthree:\n- four\n- five")"
  result="$(echo -e "$yaml" | $SIGIL -i '{{ stdin | yaml | toyaml }}')"
  [[ "$result" == "$yaml" ]]
}

@test "shell command execution" {
  result="$($SIGIL -i '{{ sh "date +%m-%d-%Y" }}')"
  [[ "$result" == "$(date +%m-%d-%Y)" ]]
}

@test "HTTP GET request" {
  result="$($SIGIL -i '{{ httpget "https://httpbin.org/get" | json | pointer "/url" }}')"
  [[ "$result" == "https://httpbin.org/get" ]]
}

@test "custom delimiters" {
  result="$(SIGIL_DELIMS={{{,}}} $SIGIL -i '{{ hello {{{ $name }}} }}' name=packer)"
  [[ "$result" == "{{ hello packer }}" ]]
}

@test "substring with range" {
  result="$($SIGIL -i '{{ "abcdefgh" | substr "1:4" }}')"
  [[ "$result" == "bcd" ]]
}

@test "substring with single index" {
  result="$($SIGIL -i '{{ "abcdefgh" | substr ":4" }}')"
  [[ "$result" == "abcd" ]]
}

@test "YAML to JSON conversion" {
  result="$(printf 'joe:\n  age: 32\n  color: red' | $SIGIL -i '{{ stdin |  yaml | tojson }}')"
  [[ "$result" == '{"joe":{"age":32,"color":"red"}}' ]]
}

@test "YAML to JSON deep conversion" {
  result="$(
    $SIGIL -i '{{ stdin |  yaml | tojson }}' <<EOF
a: Easy!
b:
  c: 2
  d:
  - 3
  - 4
c:
  list:
  - one
  - two
  - tree
EOF
  )"
  [[ "$result" == '{"a":"Easy!","b":{"c":2,"d":[3,4]},"c":{"list":["one","two","tree"]}}' ]]
}

@test "JMESPath query" {
  result="$(echo '[{"name":"bob","age":20},{"name":"jim","age":30},{"name":"joe","age":40}]' | $SIGIL -i '{{stdin | json | jmespath "[? age >= `30`].name | reverse(@)"  | join ","}}')"
  [[ "$result" == 'joe,jim' ]]
}

@test "base64 encode" {
  result="$(echo 'happybirthday' | $SIGIL -i '{{ stdin | base64enc }}')"
  [[ "$result" == "aGFwcHliaXJ0aGRheQo=" ]]
}

@test "base64 decode" {
  result="$(echo 'aGFwcHliaXJ0aGRheQo=' | $SIGIL -i '{{ stdin | base64dec }}')"
  [[ "$result" == "happybirthday" ]]
}

@test "in-place basic substitution" {
  tmpfile=$(mktemp)
  echo 'Hello, {{ $name }}' >"$tmpfile"
  $SIGIL --in-place -f "$tmpfile" name=Jeff
  result=$(cat "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "in-place preserves file permissions" {
  tmpfile=$(mktemp)
  echo 'Hello, {{ $name }}' >"$tmpfile"
  chmod 0755 "$tmpfile"
  $SIGIL --in-place -f "$tmpfile" name=Jeff
  perms=$(stat -c %a "$tmpfile" 2>/dev/null || stat -f %Lp "$tmpfile")
  rm -f "$tmpfile"
  [[ "$perms" == "755" ]]
}

@test "in-place POSIX mode" {
  tmpfile=$(mktemp)
  echo 'Hello, $name' >"$tmpfile"
  $SIGIL --in-place -p -f "$tmpfile" name=Jeff
  result=$(cat "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "in-place requires filename" {
  run $SIGIL --in-place -i 'Hello'
  [[ "$status" -ne 0 ]]
}

@test "in-place rejects stdin" {
  run bash -c "echo 'Hello' | $SIGIL --in-place"
  [[ "$status" -ne 0 ]]
}

@test "in-place error preserves original file" {
  tmpfile=$(mktemp)
  echo 'Hello, {{ $name }' >"$tmpfile"
  original=$(cat "$tmpfile")
  run $SIGIL --in-place -f "$tmpfile" name=Jeff
  result=$(cat "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "$original" ]]
}

@test "in-place with long filename flag" {
  tmpfile=$(mktemp)
  echo 'Hello, {{ $name }}' >"$tmpfile"
  $SIGIL --in-place --filename "$tmpfile" name=World
  result=$(cat "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, World" ]]
}

@test "vars-file with JSON file" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.json"
  tmpfile="${tmpfile}.json"
  echo '{"name": "Jeff"}' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file with YAML file" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.yaml"
  tmpfile="${tmpfile}.yaml"
  echo 'name: Jeff' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file with .yml extension" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.yml"
  tmpfile="${tmpfile}.yml"
  echo 'name: Jeff' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL --vars-file "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file with env file" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.env"
  tmpfile="${tmpfile}.env"
  printf '# a comment\nname=Jeff\n' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file with env file and quoted values" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.env"
  tmpfile="${tmpfile}.env"
  printf 'name="Jeff Doe"\n' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff Doe" ]]
}

@test "vars-file with env file and export prefix" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.env"
  tmpfile="${tmpfile}.env"
  printf 'export name=Jeff\n' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file CLI args override file vars" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.json"
  tmpfile="${tmpfile}.json"
  echo '{"name": "FileJeff"}' >"$tmpfile"
  result=$(echo 'Hello, {{ $name }}' | $SIGIL -V "$tmpfile" name=CLIJeff)
  rm -f "$tmpfile"
  [[ "$result" == "Hello, CLIJeff" ]]
}

@test "vars-file multiple files merge in order" {
  tmpfile1=$(mktemp)
  mv "$tmpfile1" "${tmpfile1}.json"
  tmpfile1="${tmpfile1}.json"
  tmpfile2=$(mktemp)
  mv "$tmpfile2" "${tmpfile2}.json"
  tmpfile2="${tmpfile2}.json"
  echo '{"name": "First", "color": "red"}' >"$tmpfile1"
  echo '{"name": "Second"}' >"$tmpfile2"
  result=$(echo '{{ $name }},{{ $color }}' | $SIGIL -V "$tmpfile1" -V "$tmpfile2")
  rm -f "$tmpfile1" "$tmpfile2"
  [[ "$result" == "Second,red" ]]
}

@test "vars-file with POSIX mode" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.json"
  tmpfile="${tmpfile}.json"
  echo '{"name": "Jeff"}' >"$tmpfile"
  result=$(echo 'Hello, $name' | $SIGIL -p -V "$tmpfile")
  rm -f "$tmpfile"
  [[ "$result" == "Hello, Jeff" ]]
}

@test "vars-file nonexistent file fails" {
  run $SIGIL -i 'Hello' -V /nonexistent/vars.json
  [[ "$status" -ne 0 ]]
}

@test "vars-file invalid JSON fails" {
  tmpfile=$(mktemp)
  mv "$tmpfile" "${tmpfile}.json"
  tmpfile="${tmpfile}.json"
  echo 'not json' >"$tmpfile"
  run $SIGIL -i 'Hello' -V "$tmpfile"
  rm -f "$tmpfile"
  [[ "$status" -ne 0 ]]
}

@test "default with missing variable" {
  result=$($SIGIL -i '{{ $x | default "fallback" }}')
  [[ "$result" == "fallback" ]]
}

@test "default with empty variable" {
  result=$($SIGIL -i '{{ $x | default "fallback" }}' x=)
  [[ "$result" == "fallback" ]]
}

@test "default with provided variable" {
  result=$($SIGIL -i '{{ $x | default "fallback" }}' x=hello)
  [[ "$result" == "hello" ]]
}

@test "default with dot syntax for missing variable" {
  result=$($SIGIL -i '{{ $.x | default "fallback" }}')
  [[ "$result" == "fallback" ]]
}

@test "multiple missing variables with defaults" {
  result=$($SIGIL -i '{{ $a | default "A" }}-{{ $b | default "B" }}')
  [[ "$result" == "A-B" ]]
}

@test "default with mixed provided and missing variables" {
  result=$($SIGIL -i '{{ $a | default "A" }}-{{ $b | default "B" }}' a=hello)
  [[ "$result" == "hello-B" ]]
}

@test "range still works with default variable fix" {
  result=$(echo 'Sigil is{{ range $i := seq 3 }} cool{{ end }}!' | $SIGIL)
  [[ "$result" == "Sigil is cool cool cool!" ]]
}

@test "vars-file with in-place mode" {
  varsfile=$(mktemp)
  mv "$varsfile" "${varsfile}.json"
  varsfile="${varsfile}.json"
  tmplfile=$(mktemp)
  echo '{"name": "Jeff"}' >"$varsfile"
  echo 'Hello, {{ $name }}' >"$tmplfile"
  $SIGIL --in-place -f "$tmplfile" -V "$varsfile"
  result=$(cat "$tmplfile")
  rm -f "$varsfile" "$tmplfile"
  [[ "$result" == "Hello, Jeff" ]]
}

create_root() {
  ROOT="$(mktemp -d)"
  mkdir -p "$ROOT/files/sub"
  echo -n "outside" >"$ROOT/outside.txt"
  echo -n '{"key":"value"}' >"$ROOT/files/data.json"
  echo -n "key: value" >"$ROOT/files/data.yaml"
  echo -n "aGVsbG8=" >"$ROOT/files/encoded.txt"
  echo -n 'Hello, {{ $name }}' >"$ROOT/files/hello.tmpl"
  echo -n '{{ include "name.tmpl" }}' >"$ROOT/files/sub/outer.tmpl"
  echo -n 'nested' >"$ROOT/files/sub/name.tmpl"
}

@test "allow-functions with allowed function" {
  result=$($SIGIL --allow-functions upper,default -i '{{ $name | default "jeff" | upper }}')
  [[ "$result" == "JEFF" ]]
}

@test "allow-functions with other function fails" {
  run $SIGIL --allow-functions upper -i '{{ lower "JEFF" }}'
  [[ "$status" -ne 0 ]]
  [[ "$output" == *'function "lower" not defined'* ]]
}

@test "allow-functions applies to rendered templates" {
  run $SIGIL --allow-functions render,upper -i '{{ render "{{ lower \"JEFF\" }}" }}'
  [[ "$status" -ne 0 ]]
  [[ "$output" == *'function "lower" not defined'* ]]
}

@test "allow-functions applies to included templates" {
  create_root
  echo -n '{{ lower "JEFF" }}' >"$ROOT/files/lower.tmpl"
  run $SIGIL --allow-functions include --root "$ROOT/files" -i '{{ include "lower.tmpl" }}'
  rm -rf "$ROOT"
  [[ "$status" -ne 0 ]]
  [[ "$output" == *'function "lower" not defined'* ]]
}

@test "allow-functions with empty list" {
  result=$($SIGIL --allow-functions "" -i '{{ printf "%s" "ok" }}')
  [[ "$result" == "ok" ]]
  run $SIGIL --allow-functions "" -i '{{ upper "jeff" }}'
  [[ "$status" -ne 0 ]]
}

@test "allow-functions with unknown function fails" {
  run $SIGIL --allow-functions upper,unknown -i 'Hello'
  [[ "$status" -ne 0 ]]
  [[ "$output" == *'unknown function: "unknown"'* ]]
}

@test "root allows files in the directory" {
  create_root
  result=$($SIGIL --root "$ROOT/files" -i '{{ include "hello.tmpl" "name=Jeff" }},{{ include "sub/outer.tmpl" }},{{ file "data.json" }},{{ text "data.yaml" }},{{ json "data.json" | pointer "/key" }},{{ yaml "data.yaml" | pointer "/key" }},{{ base64enc "data.yaml" }},{{ base64dec "encoded.txt" }},{{ exists "data.json" }},{{ exists "missing" }},{{ dirs "." | join "+" }},{{ files "sub" | join "+" }},{{ dir "sub" | join "+" }}')
  rm -rf "$ROOT"
  [[ "$result" == 'Hello, Jeff,nested,{"key":"value"},key: value,value,value,a2V5OiB2YWx1ZQ==,hello,true,false,sub,name.tmpl+outer.tmpl,name.tmpl+outer.tmpl' ]]
}

@test "root rejects other paths for every file function" {
  create_root
  ln -s data.json "$ROOT/files/link"
  for function in include file text json yaml base64enc base64dec exists dir dirs files; do
    for path in "../outside.txt" "$ROOT/outside.txt" "$ROOT/files/data.json" "link"; do
      run $SIGIL --root "$ROOT/files" -i "{{ $function \"$path\" }}"
      echo "$function $path: $status $output"
      [[ "$status" -ne 0 ]]
    done
  done
  rm -rf "$ROOT"
}

@test "root ignores SIGIL_PATH and the template directory" {
  create_root
  echo -n '{{ file "outside.txt" }}' >"$ROOT/main.tmpl"
  SIGIL_PATH="$ROOT" run $SIGIL --root "$ROOT/files" -f "$ROOT/main.tmpl"
  rm -rf "$ROOT"
  [[ "$status" -ne 0 ]]
}

@test "root with a missing directory fails" {
  run $SIGIL --root "" -i 'Hello'
  [[ "$status" -ne 0 ]]
  run $SIGIL --root /nonexistent -i 'Hello'
  [[ "$status" -ne 0 ]]
}

@test "file functions read any path without root" {
  create_root
  result=$($SIGIL -i "{{ file \"$ROOT/outside.txt\" }}")
  rm -rf "$ROOT"
  [[ "$result" == "outside" ]]
}

@test "stdin only exposes reading" {
  run bash -c "echo hello | $SIGIL -i '{{ (stdin).Reader.Fd }}'"
  [[ "$status" -ne 0 ]]
}

create_root_links() {
  create_root
  ln -s data.json "$ROOT/files/inside-file"
  ln -s ../outside.txt "$ROOT/files/outside-file"
  ln -s sub "$ROOT/files/inside-dir"
  ln -s .. "$ROOT/files/outside-dir"
  ln -s missing "$ROOT/files/broken"
}

@test "root rejects symlinks for every file function" {
  create_root_links
  for function in include file text json yaml base64enc base64dec exists dir dirs files; do
    for path in inside-file outside-file inside-dir outside-dir broken inside-dir/name.tmpl outside-dir/outside.txt; do
      run $SIGIL --root "$ROOT/files" -i "{{ $function \"$path\" }}"
      echo "$function $path: $status $output"
      [[ "$status" -ne 0 ]]
      [[ "$output" == *"symlinks are not allowed: ${path%%/*}"* ]]
    done
  done
  rm -rf "$ROOT"
}

@test "root rejects listing a directory that contains a symlink" {
  create_root
  ln -s name.tmpl "$ROOT/files/sub/link"
  for function in dir dirs files; do
    run $SIGIL --root "$ROOT/files" -i "{{ $function \"sub\" }}"
    echo "$function: $status $output"
    [[ "$status" -ne 0 ]]
    [[ "$output" == *"symlinks are not allowed: sub/link"* ]]
  done
  rm -rf "$ROOT"
}

@test "allow-env with POSIX variables" {
  export APP_NAME=sigil APP_PORT=80 OTHER=other SECRET=hunter2
  result=$($SIGIL --allow-env 'OTHER,APP_*' -p -i '$APP_NAME,$APP_PORT,$OTHER,$SECRET,${SECRET:-default}')
  [[ "$result" == "sigil,80,other,,default" ]]
}

@test "allow-env with var function" {
  export APP_NAME=sigil SECRET=hunter2
  result=$($SIGIL --allow-env APP_NAME -i '{{ var "APP_NAME" }},{{ var "SECRET" }}')
  [[ "$result" == "sigil," ]]
}

@test "allow-env can be repeated" {
  export ONE=1 TWO=2 SECRET=hunter2
  result=$($SIGIL --allow-env ONE --allow-env TWO -p -i '$ONE,$TWO,$SECRET')
  [[ "$result" == "1,2," ]]
}

@test "allow-env fails for required variable that is not allowed" {
  export SECRET=hunter2
  run $SIGIL --allow-env APP_NAME -p -i '${SECRET:?}'
  [[ "$status" -ne 0 ]]
  [[ "$output" != *"hunter2"* ]]
}

@test "allow-env applies to shell commands" {
  export APP_NAME=sigil SECRET=hunter2
  run $SIGIL --allow-env APP_NAME -i '{{ sh "env" }}'
  [[ "$status" -eq 0 ]]
  [[ "$output" == *"APP_NAME=sigil"* ]]
  [[ "$output" != *"hunter2"* ]]
}

@test "allow-env applies to included and rendered templates" {
  export SECRET=hunter2
  create_root
  echo -n '[{{ var "SECRET" }}]' >"$ROOT/files/secret.tmpl"
  result=$($SIGIL --allow-env "" --root "$ROOT/files" -i '{{ include "secret.tmpl" }}{{ file "secret.tmpl" | render }}')
  rm -rf "$ROOT"
  [[ "$result" == "[][]" ]]
}

@test "allow-env with empty list keeps PATH and passed variables" {
  export SECRET=hunter2
  result=$($SIGIL --allow-env "" -p -i '$name,$SECRET,$PATH' name=Jeff)
  [[ "$result" == "Jeff,,$PATH" ]]
}

@test "allow-env keeps the proxy for httpget only" {
  export HTTP_PROXY=http://127.0.0.1:1 NO_PROXY= no_proxy=
  result=$($SIGIL --allow-env "" -i '[{{ var "HTTP_PROXY" }}]')
  [[ "$result" == "[]" ]]
  run $SIGIL --allow-env "" -i '{{ httpget "http://example.invalid/" }}'
  [[ "$status" -ne 0 ]]
  [[ "$output" == *"proxyconnect"* ]]
}

@test "allow-env with invalid pattern fails" {
  run $SIGIL --allow-env 'APP_[' -i 'Hello'
  [[ "$status" -ne 0 ]]
  [[ "$output" == *'invalid environment variable pattern "APP_["'* ]]
}

@test "environment variables are available without allow-env" {
  export SECRET=hunter2
  result=$($SIGIL -p -i '$SECRET,{{ var "SECRET" }}')
  [[ "$result" == "hunter2,hunter2" ]]
}

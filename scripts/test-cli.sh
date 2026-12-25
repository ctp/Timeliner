#!/bin/zsh
# End-to-end checks for the `timeliner` tool and the AppleScript Standard Suite.
#
#   scripts/test-cli.sh path/to/Timeliner.app [closed|help|sandbox|live|applescript]...
#
# Works on temporary documents. Quit Timeliner first: `live` and `applescript`
# start the given app and quit it again. `applescript` needs Automation permission.
emulate -L zsh
app=${1:A}; shift
suites=($@)
(( $#suites )) || suites=(closed help sandbox live applescript)
for suite in $suites; do
    [[ $suite == (closed|help|sandbox|live|applescript) ]] || { print -u2 "Unknown suite: $suite"; exit 2 }
done
tool=$app/Contents/Helpers/timeliner
dir=$(mktemp -d); dir=${dir:A}
failures=0

pass() { print "  ok    $1" }
fail() { print "  FAIL  $1\n        ${2//$'\n'/$'\n'        }"; (( failures++ )) }
# ok NAME EXPECTED COMMAND... : succeeds and output contains EXPECTED
ok() {
    local name=$1 want=$2 out; shift 2
    if out=$("$@" 2>&1) && [[ $out == *"$want"* ]]; then pass $name; else fail $name "wanted: $want\ngot: $out"; fi
}
# no NAME EXPECTED COMMAND... : fails and output contains EXPECTED
no() {
    local name=$1 want=$2 out; shift 2
    if out=$("$@" 2>&1); then fail $name "should have failed; got: $out"
    elif [[ $out == *"$want"* ]]; then pass $name; else fail $name "wanted: $want\ngot: $out"; fi
}
apply() { print -r -- $1 | $tool apply - ${@:2} }
sum() { md5 -q $1/StoreContent }
script() { perl -e 'alarm 10; exec @ARGV' osascript -e "with timeout of 8 seconds" -e "tell application \"$app\"" -e "$1" -e "end tell" -e "end timeout" }
# Seconds of processor time the app has used.
processor_time() { ps -o cputime= -p $(pgrep -x Timeliner) | awk -F: '{print $1 * 60 + $2}' }
running() { pgrep -x Timeliner >/dev/null }
wait_quit() { for i in {1..50}; do running || return 0; sleep .1; done; return 1 }

[[ -x $tool ]] || { print -u2 "No timeliner tool in $app"; exit 2 }
if running; then print -u2 "Quit Timeliner first."; exit 2; fi

# Edits that must behave the same whether the document is open or closed.
edits() {
    local doc=$1 lane event
    lane=$($tool lane add --doc $doc --name Apollo --color 3498db)
    [[ $lane == ????????-* ]] && pass "add lane prints id" || fail "add lane prints id" "$lane"
    ok "lane color normalized" '"color" : "#3498DB"' $tool lane get Apollo --doc $doc --json
    event=$($tool event add --doc $doc --title "Apollo 11" --start 1969-07-16 --end 1969-07-24 --lane Apollo --description Moon)
    ok "event by id" 'lane: Apollo' $tool event get $event --doc $doc
    ok "add timed event" '' $tool event add --doc $doc --title Launch --start 1969-07-16T09:32 --lane $lane
    ok "time round trip" 'start: 1969-07-16T09:32' $tool event get Launch --doc $doc
    ok "set several fields" 'Liftoff  1969-07-17' $tool event set Launch --doc $doc --title Liftoff --start 1969-07-17 --lane ""
    ok "add era" '' $tool era add --doc $doc --name "Space Race" --start 1957 --end 1975
    ok "set era" '1957 – 1976' $tool era set "Space Race" --doc $doc --end 1976 --order 2
    ok "set lane" 'Moonshots' $tool lane set Apollo --doc $doc --name Moonshots --order 4
    ok "batch" '' apply '[{"op":"add","type":"lane","name":"Gemini"},
        {"op":"add","type":"event","title":"G4","start":"1965-06","lane":"Gemini"},
        {"op":"set","type":"event","target":"Apollo 11","end":null},
        {"op":"delete","type":"era","target":"Space Race"},
        {"op":"delete","type":"lane","target":"Moonshots"}]' --doc $doc
    ok "batch output names each item" 'Added lane "Labelled"' apply '[{"op":"add","type":"lane","name":"Labelled"}]' --doc $doc
    ok "batch-added lane is linked" 'lane: Gemini' $tool event get G4 --doc $doc
    ok "lane delete keeps events" 'Apollo 11  1969-07-16' $tool event list --doc $doc
    ok "era deleted" 'Eras (0)' $tool doc show --doc $doc
    ok "delete event" 'Deleted' $tool event delete Liftoff --doc $doc

    local before=$($tool doc show --doc $doc --json)
    no "impossible date" 'not a valid date' $tool event add --doc $doc --title x --start 2026-02-31
    no "negative year" 'not a valid date' $tool event add --doc $doc --title x --start=-44
    no "end before start" 'before the start' $tool event add --doc $doc --title x --start 2026 --end 2025
    no "unknown lane" 'No lane named' $tool lane set Nope --doc $doc --color '#fff000'
    no "bad color" 'not a valid color' $tool lane set Gemini --doc $doc --color blue
    no "nothing to set" 'at least one field' $tool lane set Gemini --doc $doc
    no "bad batch names the edit" 'Operation 2 of 2' apply '[{"op":"add","type":"lane","name":"Z"},{"op":"add","type":"event","title":"q","start":"2026","lane":"Zz"}]' --doc $doc
    no "misspelled field" 'Unknown field "nme"' apply '[{"op":"add","type":"lane","nme":"Z"}]' --doc $doc
    no "missing field" '"type" is missing' apply '[{"op":"add","name":"Z"}]' --doc $doc
    [[ $before == "$($tool doc show --doc $doc --json)" ]] && pass "failures change nothing" || fail "failures change nothing"

    $tool lane add --doc $doc --name Twin >/dev/null; $tool lane add --doc $doc --name Twin >/dev/null
    no "ambiguous name" 'Use an id' $tool lane delete Twin --doc $doc
}

closed() {
    print closed
    local doc=$dir/Closed.timeliner
    ok "create" $doc $tool doc new $doc
    edits $doc
    [[ ! -s $doc/StoreContent-wal ]] && pass "no edits left in the log" || fail "no edits left in the log"
    cp $doc/StoreContent $dir/only; mkdir $dir/Only.timeliner; mv $dir/only $dir/Only.timeliner/StoreContent
    ok "main file is complete alone" 'G4' $tool event list --doc $dir/Only.timeliner
    # Medium batches are where edits can be left in SQLite's log, and only sometimes.
    local edits i big left=0
    for i in {1..39}; do edits+="{\"op\":\"add\",\"type\":\"event\",\"title\":\"E$i\",\"start\":\"2026\"},"; done
    for i in {1..5}; do
        big=$dir/Big$i.timeliner
        $tool doc new $big >/dev/null; apply "[${edits%,}]" --doc $big >/dev/null || (( left++ ))
        [[ -s $big/StoreContent-wal ]] && (( left++ ))
    done
    (( left == 0 )) && pass "batches are in the main file" || fail "batches are in the main file" "$left of 5 left edits in the log"
    local before=$(sum $doc); $tool doc show --doc $doc >/dev/null
    [[ $before == $(sum $doc) ]] && pass "reading doesn't modify" || fail "reading doesn't modify"
    no "no overwrite on create" 'already exists' $tool doc new $doc
    no "missing file" "doc new" $tool lane list --doc $dir/none.timeliner
    no "missing file, bare name" "doc new" $tool lane list --doc none.timeliner
    no "nothing open" 'No document is open' $tool lane list
    no "save needs an open document" "isn't open" $tool doc save --doc $doc
    chmod a-w $doc/StoreContent; no "read-only file" 'read-only' $tool lane add --name x --doc $doc; chmod u+w $doc/StoreContent
    mkdir $dir/cwd; (cd $dir/cwd && $tool lane list --doc $doc >/dev/null)
    [[ -z $(ls -A $dir/cwd) ]] && pass "leaves no files behind" || fail "leaves no files behind" "$(ls -A $dir/cwd)"
    running && fail "app stayed closed" || pass "app stayed closed"
}

# Prints the examples from a command's help, exactly as shown.
examples() {
    $tool help ${=1} | awk '/^(EXAMPLES?|QUICK START)$/ {on=1; next} on && /^[^ ]/ {exit} on'
}
# Runs a command's examples, stopping at the first error.
run_examples() {
    local text=$(examples $1)
    [[ -n $text ]] || { print "no examples"; return 1 }
    (cd $2 && zsh -ec "timeliner() { '$tool' \"\$@\" }
$text")
}

help() {
    print help
    local command work=$dir/help
    mkdir -p $work/start
    # The last quick start line opens the app, which the live suite covers.
    (cd $work/start && zsh -ec "timeliner() { [[ \"\$1 \$2\" == 'doc open' ]] || '$tool' \"\$@\" }
$(examples "")") >/dev/null 2>&1 && pass "quick start" || fail "quick start"
    ok "quick start result" 'Apollo 11' $tool event list --doc $work/start/Space.timeliner
    for command in {lane,event,era}\ {list,get,add,set,delete} "doc show" "doc list" apply; do
        rm -rf $work/one; cp -R $work/start $work/one
        ok "$command" '' run_examples $command $work/one
    done
    mkdir $work/new; ok "doc new" Space.timeliner run_examples "doc new" $work/new
    local long=$(for command in "" apply {doc,lane,event,era} {lane,event,era}\ {list,get,add,set,delete} doc\ {list,new,open,save,show,set}; do
        $tool help ${=command} | awk 'length > 80 && !/^USAGE/'; done)
    [[ -z $long ]] && pass "fits 80 columns" || fail "fits 80 columns" $long
}

# Runs the tool in a sandbox: boxed RULES ARGUMENTS...
boxed() { sandbox-exec -p "(version 1)(allow default)$1" $tool ${@:2} }

sandbox() {
    print sandbox
    local work=$dir/sandbox before name rules command
    local doc=$work/Doc.timeliner batch=$work/batch.json
    mkdir $work; $tool doc new $doc >/dev/null
    print '[{"op":"add","type":"lane","name":"Boxed"}]' > $batch
    before=$(sum $doc)
    ok "harmless sandbox" '' boxed '' lane list --doc $doc
    # The second hides running copies of the app but leaves file coordination working.
    for name rules in \
        "no file coordination" '(deny mach-lookup (global-name "com.apple.FileCoordination"))' \
        "no app lookup" '(deny mach-lookup (global-name "com.apple.coreservices.launchservicesd"))' \
        "no services" '(deny mach-lookup)'; do
        for command in "doc new $work/New.timeliner" "doc list" "doc open $doc" "doc save --doc $doc" \
            "doc show --doc $doc" "lane add --name Boxed --doc $doc" "apply $batch --doc $doc"; do
            no "$name: ${command%% [-/]*}" 'outside the sandbox' boxed $rules ${=command}
        done
        ok "$name: help still works" 'QUICK START' boxed $rules --help
    done
    rules='(deny file-write*)'
    no "no writing: doc new" "didn't permit" boxed $rules doc new $work/New.timeliner
    no "no writing: doc show" "didn't permit" boxed $rules doc show --doc $doc
    no "no writing: lane add" "didn't permit" boxed $rules lane add --name Boxed --doc $doc
    [[ $before == $(sum $doc) && ! -s $doc/StoreContent-wal ]] && pass "document unchanged" || fail "document unchanged"
    rm -r $doc $batch; [[ -z $(ls -A $work) ]] && pass "nothing left behind" || fail "nothing left behind" "$(ls -A $work)"
}

live() {
    print live
    local doc=$dir/Live.timeliner copy=$dir/Copy.timeliner other=$dir/Other.timeliner before
    $tool doc new $doc >/dev/null; $tool doc new $other >/dev/null
    open -g -n -F $app
    ok "open" Live.timeliner $tool doc open $doc --background
    before=$(sum $doc)
    edits $doc
    ok "only open document is the default" 'G4' $tool event list
    ok "by name" 'G4' $tool event list --doc Live
    ok "unsaved changes reported" '"modified" : true' $tool doc list --json
    before=$(sum $doc)
    no "hidden app: no second writer" 'outside the sandbox' \
        boxed '(deny mach-lookup (global-name "com.apple.coreservices.launchservicesd"))' lane add --name Boxed --doc $doc
    no "socket blocked" "didn't permit access to the running" boxed '(deny network*)' lane add --name Boxed --doc $doc
    [[ $before == $(sum $doc) ]] && pass "sandboxed edits changed nothing" || fail "sandboxed edits changed nothing"
    ok "save" '' $tool doc save
    ok "saved" '"modified" : false' $tool doc list --json
    ok "today line" '"todayLine" : false' $tool doc set --today-line off --json
    no "save as refuses to replace" 'already exists' $tool doc save --as $other
    ok "save as" Copy.timeliner $tool doc save --as $copy
    ok "edit after save as" '' $tool event add --title AfterCopy --start 2001
    ok "save copy" '' $tool doc save
    ok "closed file edited while app runs" '' $tool lane add --name Direct --doc $other
    ok "still closed" "isn't open" eval '$tool doc save --doc $other 2>&1 || true'
    pkill -x Timeliner; wait_quit || fail "quit"
    ok "copy has the edit" 'AfterCopy' $tool event list --doc $copy
    ok "original has earlier edits" 'G4' $tool event list --doc $doc
    [[ $($tool event list --doc $doc) != *AfterCopy* ]] && pass "original lacks later edit" || fail "original lacks later edit"
    local work=$dir/livehelp; mkdir $work; $tool doc new $work/Space.timeliner >/dev/null
    open -g -n -F $app
    ok "help: doc open" Space run_examples "doc open" $work
    ok "help: doc set" Space run_examples "doc set" $work
    ok "help: doc list" Space.timeliner run_examples "doc list" $work
    ok "help: doc save" "Space Copy" run_examples "doc save" $work
    pkill -x Timeliner; wait_quit || fail "quit"
    ls ~/Library/Application\ Support/Timeliner/*.sock(N) | grep -q . && print "  note  socket left after kill; removed at next launch"
}

applescript() {
    print applescript
    local a=$dir/A.timeliner b=$dir/B.timeliner
    $tool doc new $a >/dev/null
    open -g -n -F $app; sleep 1.5
    ok "count" 0 script 'count documents'
    ok "open" A script "open POSIX file \"$a\""; sleep .5
    ok "name and file" 'A.timeliner' script 'get {name, modified, file} of document 1'
    ok "exists" true script 'exists document 1'
    ok "make" Untitled script 'make new document'; sleep .5
    ok "count two" 2 script 'count documents'
    ok "cli sees both" Untitled $tool doc list
    ok "cli edits untitled" '' $tool lane add --name FromCLI --doc Untitled
    ok "save in" '' script "save document \"Untitled\" in POSIX file \"$b\""; sleep .5
    ok "close without saving" '' script 'close document "B.timeliner" saving no'; sleep .5
    ok "count one" 1 script 'count documents'
    $tool lane add --name Edited --doc $a >/dev/null
    ok "modified" true script 'get modified of document 1'
    ok "save" '' script 'save document 1'; sleep .5
    ok "window document" A.timeliner script 'get name of document of window 1'
    ok "not modified after save" false script 'get modified of document 1'
    $tool lane add --name Unsaved --doc $a >/dev/null
    ok "close window" '' script 'close window 1'; sleep .5
    ok "count none" 0 script 'count documents'
    # Closing an empty document while another is open once left the app using a full core.
    $tool doc new $dir/E1.timeliner >/dev/null; $tool doc new $dir/E2.timeliner >/dev/null
    $tool doc open $dir/E1.timeliner --background >/dev/null; $tool doc open $dir/E2.timeliner --background >/dev/null
    script 'close document 1' >/dev/null; script 'close document 1' >/dev/null; sleep 1
    local start=$(processor_time); sleep 2
    local used=$(( $(processor_time) - start ))
    (( used < 0.5 )) && pass "idle after closing empty documents" || fail "idle after closing empty documents" "used $used s of processor time in 2 s"
    ok "quit" '' script quit
    wait_quit && pass "app quit" || { fail "app quit"; pkill -x Timeliner; wait_quit }
    ok "script save reached disk" Edited $tool lane list --doc $a
    ok "closing keeps unsaved edits" Unsaved $tool lane list --doc $a
    ok "script save-in reached disk" FromCLI $tool lane list --doc $b
}

for suite in $suites; do $suite; done
rm -rf $dir
(( failures )) && { print "$failures failed"; exit 1 }
print "all passed"

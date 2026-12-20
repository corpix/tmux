#!/bin/sh

# Shading a floating pane hides its content and leaves only the header row:
# the panes below show through, the pane geometry is unchanged, a title is
# drawn on the top border row even with pane-border-status off, a double
# click on the header toggles the shading, and clicks in the hidden body
# pass through to the pane below.

PATH=/bin:/usr/bin
TERM=screen
LC_ALL=C.UTF-8
export PATH TERM LC_ALL

[ -z "$TEST_TMUX" ] && TEST_TMUX=$(readlink -f ../tmux)

DIR=$(mktemp -d) || exit 1
INNER="$TEST_TMUX -Lshade-inner-$$ -f/dev/null"
OUTER="$TEST_TMUX -Lshade-outer-$$ -f/dev/null"
FLOATER=$DIR/floater.sh
UNDER=$DIR/under.sh
CAPTURE=$DIR/capture

fail()
{
	echo "$*" >&2
	[ -s "$CAPTURE" ] && cat "$CAPTURE" >&2
	exit 1
}

cleanup()
{
	$OUTER kill-server 2>/dev/null
	$INNER kill-server 2>/dev/null
	rm -rf "$DIR"
}
trap cleanup 0 1 15

wait_outer_has()
{
	i=0
	while [ "$i" -lt 50 ]; do
		$OUTER capture-pane -p -t outer:0.0 >"$CAPTURE" 2>/dev/null || true
		grep -q "$1" "$CAPTURE" && return 0
		sleep 0.1
		i=$((i + 1))
	done
	fail "outer client did not show $1"
}

wait_outer_lacks()
{
	i=0
	while [ "$i" -lt 50 ]; do
		$OUTER capture-pane -p -t outer:0.0 >"$CAPTURE" 2>/dev/null || true
		grep -q "$1" "$CAPTURE" || return 0
		sleep 0.1
		i=$((i + 1))
	done
	fail "outer client still shows $1"
}

# Send a mouse event. tmux completes SGR mouse parsing on the final byte,
# so no terminator is sent: a stray key here would be delivered to the
# active pane and unshade it.
mouse()
{
	sequence=$(printf '\033[<%s;%s;%s%s' \
	    "$1" "$(($2 + 1))" "$(($3 + 1))" "$4")
	$OUTER send-keys -t outer:0.0 -l "$sequence" || exit 1
}

wait_flag()
{
	i=0
	while [ "$i" -lt 50 ]; do
		[ "$($INNER display -p -t "$FLOAT" '#{pane_shaded_flag}')" = "$1" ] &&
		    return 0
		sleep 0.1
		i=$((i + 1))
	done
	fail "pane_shaded_flag did not become $1"
}

# Floating pane content: fill rows so overwriting is visible. After the
# marker appears, print at a body row using an explicit cursor position so
# the shaded-output-leak case can verify process output stays hidden.
cat >"$FLOATER" <<EOF
i=2
while [ "\$i" -le 9 ]; do
	printf '\033[%d;3H%s' "\$i" 'FFFFFFFFFFFFFFFFFF'
	i=\$((i + 1))
done
while [ ! -f "$DIR/leak" ]; do
	sleep 0.1
done
printf '\033[4;5HLEAKEDCURSOR'
while [ ! -f "$DIR/leak2" ]; do
	sleep 0.1
done
printf '\033[5;5HLEAKEDRESIZE'
sleep 100
EOF

# Under pane content: fill the whole window.
cat >"$UNDER" <<'EOF'
i=1
while [ "$i" -le 20 ]; do
	printf '\033[%d;1H%s' "$i" 'UUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUU'
	i=$((i + 1))
done
sleep 100
EOF

$INNER new-session -d -s inner -x 60 -y 20 "sh '$UNDER'" || exit 1
$INNER set-option -g status off || exit 1
$INNER set-option -g window-size manual || exit 1
$INNER set-option -g mouse on || exit 1
$INNER set-option -g pane-border-status off || exit 1

# Floating pane on top of the under pane.
FLOAT=$($INNER new-pane -d -PF '#{pane_id}' -x 20 -y 10 -X 20 -Y 6 \
    "sh '$FLOATER'") || fail "new-pane failed"

$INNER select-pane -T SHADEDTITLE -t "$FLOAT" || exit 1

$OUTER set-option -g status off \; \
    set-option -g window-size manual \; \
    set-option -g default-terminal screen \; \
    new-session -d -s outer -x 60 -y 20 \
    "$TEST_TMUX" -Lshade-inner-$$ -f/dev/null attach-session -t inner ||
    exit 1

wait_outer_has FFFFFFFFFF
sleep 1

geometry=$($INNER display -p -t "$FLOAT" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height}')

# Shading hides the content, shows the title, keeps the geometry and lets
# the under pane show through.
$INNER shade-pane -t "$FLOAT" || exit 1
wait_outer_has SHADEDTITLE
wait_outer_lacks FFFFFFFFFF
$OUTER capture-pane -p -t outer:0.0 >"$CAPTURE"
[ "$($INNER display -p -t "$FLOAT" '#{pane_shaded_flag}')" = "1" ] ||
    fail "pane_shaded_flag is not 1 after shade-pane"
[ "$geometry" = "$($INNER display -p -t "$FLOAT" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height}')" ] ||
    fail "geometry changed after shading"
[ "$(grep -c '^[[:space:]]*U' "$CAPTURE")" -gt 10 ] ||
    fail "under pane content not visible below shaded pane"

# A click in the hidden body selects the pane below, not the shaded pane.
set -- $geometry
mouse 0 "$(($1 + 10))" "$(($2 + 5))" M
mouse 0 "$(($1 + 10))" "$(($2 + 5))" m
sleep 1
UNDER_ID=$($INNER list-panes -F '#{pane_id}' | grep -vx "$FLOAT")
[ -n "$UNDER_ID" ] || fail "could not find the under pane"
[ "$($INNER display -p '#{pane_id}')" = "$UNDER_ID" ] ||
    fail "click in shaded body did not select the pane below"

# Double click on the header row toggles the shading: the header is the
# border row above the pane content (pane_top - 1), spanning from
# pane_left. Sleep first so the click sequence from the previous click
# resets.
sleep 1
mouse 0 "$1" "$(($2 - 1))" M
mouse 0 "$1" "$(($2 - 1))" m
mouse 0 "$1" "$(($2 - 1))" M
mouse 0 "$1" "$(($2 - 1))" m
wait_flag 0
wait_outer_has FFFFFFFFFF

# And again to shade, this time with the double click.
sleep 1
mouse 0 "$1" "$(($2 - 1))" M
mouse 0 "$1" "$(($2 - 1))" m
mouse 0 "$1" "$(($2 - 1))" M
mouse 0 "$1" "$(($2 - 1))" m
wait_flag 1
wait_outer_lacks FFFFFFFFFF

# Unshading restores the content.
$INNER shade-pane -t "$FLOAT" || exit 1
wait_outer_has FFFFFFFFFF

# Keyboard selection unshades until the pane loses focus again. The pane is
# unshaded at this point (the previous shade-pane toggled it), so shade it
# first.
$INNER shade-pane -t "$FLOAT" || exit 1
wait_outer_lacks FFFFFFFFFF
$INNER select-pane -t "$UNDER_ID" || exit 1
sleep 0.2
$INNER select-pane -t "$FLOAT" || exit 1
[ "$($INNER display -p -t "$FLOAT" '#{pane_shaded_flag}')" = "0" ] ||
    fail "keyboard selection did not unshade"
$INNER select-pane -t "$UNDER_ID" || exit 1
sleep 0.2
[ "$($INNER display -p -t "$FLOAT" '#{pane_shaded_flag}')" = "1" ] ||
    fail "shaded state was not restored on focus loss"
wait_outer_lacks FFFFFFFFFF

# An explicit unshade is not restored on focus loss.
$INNER shade-pane -u -t "$FLOAT" || exit 1
$INNER select-pane -t "$FLOAT" || exit 1
$INNER select-pane -t "$UNDER_ID" || exit 1
sleep 0.2
[ "$($INNER display -p -t "$FLOAT" '#{pane_shaded_flag}')" = "0" ] ||
    fail "explicit unshade was unexpectedly restored"

# Process output must not escape a shaded pane body (cursor moves / repaint).
$INNER shade-pane -t "$FLOAT" || exit 1
wait_flag 1
wait_outer_lacks FFFFFFFFFF
: >"$DIR/leak"
i=0
while [ "$i" -lt 50 ]; do
	$OUTER capture-pane -p -t outer:0.0 >"$CAPTURE" 2>/dev/null || true
	grep -q LEAKEDCURSOR "$CAPTURE" && fail "shaded pane output leaked into body"
	sleep 0.1
	i=$((i + 1))
done

# After unshade the pane is fully redrawn and the output becomes visible.
$INNER shade-pane -u -t "$FLOAT" || exit 1
wait_flag 0
wait_outer_has LEAKEDCURSOR

# Resize while shaded, then process repaint/output must also stay hidden.
$INNER shade-pane -t "$FLOAT" || exit 1
wait_flag 1
$INNER resize-pane -t "$FLOAT" -x 22 -y 9 || exit 1
: >"$DIR/leak2"
i=0
while [ "$i" -lt 50 ]; do
	$OUTER capture-pane -p -t outer:0.0 >"$CAPTURE" 2>/dev/null || true
	grep -q LEAKEDRESIZE "$CAPTURE" && fail "shaded pane output leaked after resize"
	sleep 0.1
	i=$((i + 1))
done
$INNER shade-pane -u -t "$FLOAT" || exit 1
wait_flag 0
wait_outer_has LEAKEDRESIZE

exit 0

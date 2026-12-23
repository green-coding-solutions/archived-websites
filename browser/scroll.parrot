# Parrot recording v2
# MEASURED phase 2: scroll down for 5 s, 25 wheel ticks 200 ms apart. The same
# macro as 1000-websites parrot/firefox/scroll.parrot. The phase ends on
# browser/phase-clock.sh's 7 s deadline. A wheel tick is not a fixed distance,
# so this is five seconds of scrolling, not a fixed distance.

startcommand = bash /tmp/repo/browser/launch-firefox.sh /tmp/parrot-profile-measure about:blank
windowtitle  = Mozilla Firefox
windowclass  = firefox

log Scroll down: 25 wheel-down ticks over 5 s
mousemove 720 500
label scroll_down
# The wait has to come first in the loop body: `loop` clears a pending wait.
wait 0.19
mousedown 5
wait 0.01
mouseup 5
loop scroll_down 25
log Scroll complete: 5 s of scrolling

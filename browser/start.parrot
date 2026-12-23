# Parrot recording v2
# Hidden: bring Firefox up on a blank page, as 1000-websites
# parrot/firefox/start.parrot does. Written by hand, there is nothing to record.
# The page is NOT on the command line: the measured Alt+Home in visit.parrot is
# the first time this browser asks for it.
#
# windowclass is the res_CLASS of Firefox 155: WM_CLASS = ("Navigator", "firefox").

startcommand = bash /tmp/repo/browser/launch-firefox.sh /tmp/parrot-profile-measure about:blank
windowtitle  = Mozilla Firefox
windowclass  = firefox

# A copy of the synced template uses 1.4 s of CPU in its first second and then
# next to nothing (measured in 1000-websites on 2026-11-30).
wait 3
# Click into the content area, so that Alt+Home is a navigation and not an
# address-bar keystroke, and the pointer is where scroll.parrot needs it.
mousemove 720 500
wait 0.3
mousedown 1
wait 0.1
mouseup 1
wait 1
log Browser ready: Firefox is up on a blank page with a cold cache

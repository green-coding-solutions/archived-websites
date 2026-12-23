# Parrot recording v2
# MEASURED phase 1: load the archived page and idle for 30 s. The same macro as
# 1000-websites parrot/firefox/visit.parrot. Alt+Home goes to the home page,
# which browser/fresh-profile.sh set to the archived page's URL. The phase ends
# on browser/phase-clock.sh's 33 s deadline.

startcommand = bash /tmp/repo/browser/launch-firefox.sh /tmp/parrot-profile-measure about:blank
windowtitle  = Mozilla Firefox
windowclass  = firefox

log Visit page: navigate to the archived page and idle for 30 s
wait 0.1
keydown Alt_L
wait 0.05
keydown Home
wait 0.05
keyup Home
wait 0.05
keyup Alt_L
wait 30
log Page loaded and idled: 30 s after the navigation was started

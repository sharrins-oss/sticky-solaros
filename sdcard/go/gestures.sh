# gestures.sh: tilt rotates the screen, swipe down from the top edge reboots,
# and a swipe in from the left edge sends ALT-LEFT. No scale-changing swipes.
# Run it from /.shell/startup with:  sh /go/gestures.sh
gesture unbind all
gesture bind source=imu0 gesture=tilt direction=north -- display orientation display0 0
gesture bind source=imu0 gesture=tilt direction=east -- display orientation display0 90
gesture bind source=imu0 gesture=tilt direction=south -- display orientation display0 180
gesture bind source=imu0 gesture=tilt direction=west -- display orientation display0 270
gesture bind source=touch0 gesture=edge-swipe direction=south -- reboot
gesture bind source=touch0 gesture=edge-swipe direction=east -- input emit ALT-LEFT
job start gestures

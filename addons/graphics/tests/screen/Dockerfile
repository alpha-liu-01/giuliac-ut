# For test_rate.sh and test_compositor.sh: an X and a Wayland screen in the container's memory
FROM debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends xvfb xdotool weston x11-utils x11-apps && rm -rf /var/lib/apt/lists/*

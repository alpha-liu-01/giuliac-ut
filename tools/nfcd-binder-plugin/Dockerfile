# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): nfcd-binder-plugin's build dependencies.
FROM giuliac-biometryd-cross
RUN apt-get update && \
    apt-get install -y --no-install-recommends libnfcd-dev:arm64 libnfcdef-dev:arm64 libncicore-dev:arm64 \
        libnciplugin-dev:arm64 libgbinder-dev:arm64 libglibutil-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*

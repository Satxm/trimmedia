FROM debian:bookworm

ARG TARGETARCH

ENV LD_LIBRARY_PATH=/usr/trim/lib:/usr/trim/lib/mediasrv/lib \
    LOG_LEVEL=info \
    MEDIA_DIRS=/vol1/1000/music \
    USER_NAME=admin \
    PUID=1000 \
    GUID=1000

RUN apt update && \
    apt install -y --no-install-recommends \
        ca-certificates clinfo openssl sqlite3 ffmpeg \
        libaacs0 libass9 libbdplus0 libbluray2 libdrm2 libegl1 \
        libegl1 libgles2 libjemalloc2 libmp3lame0 libopenmpt0 \
        libopus0 libpci3 libsoxr0 libtcmalloc-minimal4 libtheora0 \
        libva2 libva-drm2 libvorbisenc2 libvpx7 libwebp7 libwebpmux3 \
        libx264-164 libx265-199 libzmq5 libzvbi0 mesa-opencl-icd \
        mesa-va-drivers ocl-icd-libopencl1 va-driver-all \
        $(if [ "$TARGETARCH" = "amd64" ]; then echo "intel-opencl-icd"; fi) && \
    apt clean && \
    rm -rf /var/lib/apt/lists/*

ADD ./mediasrv-${TARGETARCH}.tgz /usr/trim/
ADD ./trim.music-${TARGETARCH}.tgz /var/apps/trim.music/

VOLUME ["/vol1/1000/music", "/var/apps/trim.music/var", "/var/apps/trim.music/meta"]

WORKDIR /var/apps/trim.music

EXPOSE 8007

ENTRYPOINT ["/var/apps/trim.music/start.sh"]

CMD []

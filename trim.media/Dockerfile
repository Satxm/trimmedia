FROM debian:bookworm

ARG TARGETARCH

ENV LD_LIBRARY_PATH=/usr/trim/lib:/usr/trim/lib/mediasrv/lib \
    LOG_LEVEL=info \
    MEDIA_DIRS=/vol1/1000/media \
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
ADD ./trim.media-${TARGETARCH}.tgz /var/apps/trim.media/

VOLUME ["/vol1/1000/media", "/vol1/@appdata/trim.media", "/vol1/@appmeta/trim.media"]

WORKDIR /var/apps/trim.media

EXPOSE 8005

ENTRYPOINT ["/var/apps/trim.media/start.sh"]

CMD []

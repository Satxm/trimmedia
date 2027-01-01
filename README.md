# 📦 Docker 部署飞牛影视 / 飞牛音乐


## 镜像

### 飞牛影视

```docker-compose.yml
services:
  trimmedia:
    image: ghcr.io/satxm/trimmedia:latest # ghcr.io
    # image: satxm/trimmedia:latest # docker hub
    # image: trimmedia:latest # localbuild
    container_name: trimmedia
    restart: always
    # runtime: nvidia
    environment:
      - PUID=${PUID:-1000}
      - GUID=${GUID:-1000}
      - MEDIA_DIRS=/vol1/1000/media
      # - USER_NAME=${USER_NAME:-admin}
      # - NVIDIA_VISIBLE_DEVICES=all
      # - NVIDIA_DRIVER_CAPABILITIES=all
    network_mode: host
    # 如果不使用 host 网络模式，请移除上行，并取消下方 ports 的注释
    # ports:
      # - '8005:8005'
    devices:
      - '/dev/dri:/dev/dri'
    volumes:
      - '<媒体文件夹>:/vol1/1000/media'
      - '<数据文件夹>:/vol1/@appdata/trim.media'
      - '<元信息文件夹>:/vol1/@appmeta/trim.media'
      - '/dev/dri/by-path:/dev/dri/by-path'
```


```
docker pull ghcr.io/satxm/trimmedia:latest # ghcr.io
docker pull satxm/trimmedia:latest # docker hub
```
### 飞牛音乐

```docker-compose.yml
services:
  trimmusic:
    image: ghcr.io/satxm/trimmusic:latest # ghcr.io
    # image: satxm/trimmusic:latest # docker hub
    # image: trimmusic:latest # localbuild
    container_name: trimmusic
    restart: always
    environment:
      - PUID=${PUID:-1000}
      - GUID=${GUID:-1000}
      - MEDIA_DIRS=/vol1/1000/music
      # - USER_NAME=${USER_NAME:-admin}
    network_mode: host
    # 如果不使用 host 网络模式，请移除上行，并取消下方 ports 的注释
    # ports:
      # - '8005:8005'
    volumes:
      - '<音乐文件夹>:/vol1/1000/music'
      - '<数据文件夹>:/var/apps/trim.music/var'
      - '<元信息文件夹>:/var/apps/trim.music/meta'
```

```
docker pull ghcr.io/satxm/trimmusic:latest # ghcr.io
docker pull satxm/trimmusic:latest # docker hub
```

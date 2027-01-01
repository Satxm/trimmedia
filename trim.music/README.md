# 📦 trimmusic 飞牛音乐

## 🚀 快速部署

### 使用 Docker 命令

```bash
docker run -d \
  -e PUID=$(id -u) \
  -e GUID=$(id -g) \
  -e USER_NAME=admin \
  -e MEDIA_DIRS=/vol1/1000/music \
  -v <音乐文件夹>:/vol1/1000/music \
  -v <数据文件夹>:/var/apps/trim.music/var \
  -v <元信息文件夹>:/var/apps/trim.music/meta \
  --network host \
  --name trimmusic \
  ghcr.io/satxm/trimmusic:latest # ghcr.io
  # satxm/trimmusic:latest # docker hub
  # trimmusic:latest # localbuild
```
### 使用 Docker Compose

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

### 镜像

```
docker pull ghcr.io/satxm/trimmusic:latest # ghcr.io
docker pull satxm/trimmusic:latest # docker hub
```

## ⚙️ 配置说明

### 网络模式
- Host 模式（推荐）：使用 `--network host` 或 `network_mode: host`。
- - 优点：无需手动映射端口，容器直接使用宿主机网络，性能更好。
- - 注意：启用此模式后，不需要 再配置 `-p` 或 `ports`。

- 桥接模式：如果必须映射端口，请移除 `network` 配置，并取消 `ports` 的注释，格式为 `-p <宿主机端口>:8005`。

### 登录凭据

- 默认用户名：`admin`
- 默认密码：`123456`
- 修改用户名：可以通过环境变量 `USER_NAME` 进行修改，但默认密码保持不变。

## 构建：

使用 `mediasrv.sh` 生成 `mediasrv-amd64.tgz` 和 `mediasrv-amd64.tgz` 文件。
使用 `trim-music.sh` 生成 `trim.music-amd64.tgz` 和 `trim.music-arm64.tgz` 文件。

将上述 tgz 压缩包及 `Dockerfile` 放在同一目录下，执行：

```bash
docker run --privileged --rm tonistiigi/binfmt --install arm64
docker build --platform linux/amd64 -t trimmusic:amd64 .
docker build --platform linux/arm64 -t trimmusic:arm64 .
docker build --platform linux/amd64,linux/arm64 -t trimmusic:latest .
```

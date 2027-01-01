# 📦 trimmedia 飞牛影视

## 🚀 快速部署

### 使用 Docker 命令

```bash
docker run -d \
  -e PUID=$(id -u) \
  -e GUID=$(id -g) \
  -e USER_NAME=admin \
  -e MEDIA_DIRS=/vol1/1000/media \
  # -e NVIDIA_VISIBLE_DEVICES=all \
  # -e NVIDIA_DRIVER_CAPABILITIES=all \
  --device /dev/dri:/dev/dri \
  -v /dev/dri/by-path:/dev/dri/by-path \
  -v <媒体文件夹>:/vol1/1000/media \
  -v <数据文件夹>:/vol1/@appdata/trim.media \
  -v <元信息文件夹>:/vol1/@appmeta/trim.media \
  # --runtime nvidia \
  --network host \
  --name trimmedia \
  ghcr.io/satxm/trimmedia:latest # ghcr.io
  # satxm/trimmedia:latest # docker hub
  # trimmedia:latest # localbuild
```
### 使用 Docker Compose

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

### 镜像

```
docker pull ghcr.io/satxm/trimmedia:latest # ghcr.io
docker pull satxm/trimmedia:latest # docker hub
```

## ⚙️ 配置说明

### NVIDIA GPU

如果要用 N 卡转码，需要宿主机装好 NVIDIA 驱动和 nvidia-container-toolkit

**NVIDIA 机器**：启用 `runtime: nvidia` 与两条 `NVIDIA_*` ，**不要**与 `devices: /dev/dri` 同时使用；

**Intel/AMD 机器**：删掉 `runtime: nvidia` 与两条 `NVIDIA_*`，改用 `devices: - /dev/dri:/dev/dri`。

### 网络模式
- Host 模式（推荐）：使用 `--network host` 或 `network_mode: host`。
- - 优点：无需手动映射端口，容器直接使用宿主机网络，性能更好。
- - 注意：启用此模式后，不需要 再配置 `-p` 或 `ports`。

- 桥接模式：如果必须映射端口，请移除 `network` 配置，并取消 `ports` 的注释，格式为 `-p <宿主机端口>:8005`。

### 登录凭据

- 默认用户名：`admin`
- 默认密码：`123456`
- 修改用户名：可以通过环境变量 `USER_NAME` 进行修改，但默认密码保持不变。

### 硬件映射

- `--device /dev/dri:/dev/dri` : 显卡设备映射，将宿主机上的 `/dev/dri` 整个目录挂载到容器内的相同路径
- `-v /dev/dri/by-path:/dev/dri/by-path` : 必须映射，`by-path` 目录包含了通过系统总线路径（如 PCI 总线）链接到实际 DRI 设备的符号链接

## 构建：

使用 `mediasrv.sh` 生成 `mediasrv-amd64.tgz` 和 `mediasrv-amd64.tgz` 文件。
使用 `trim-media.sh` 生成 `trim.media-amd64.tgz` 和 `trim.media-arm64.tgz` 文件。

将上述 tgz 压缩包及 `Dockerfile` 放在同一目录下，执行：

```bash
docker run --privileged --rm tonistiigi/binfmt --install arm64
docker build --platform linux/amd64 -t trimmedia:amd64 .
docker build --platform linux/arm64 -t trimmedia:arm64 .
docker build --platform linux/amd64,linux/arm64 -t trimmedia:latest .
```

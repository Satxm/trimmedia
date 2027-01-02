# trim.media / trim.music 的 Docker 容器部署

## 目录

- [一、项目概览](#一项目概览)
- [二、快速部署](#二快速部署)
- [三、配置说明](#三配置说明)
- [四、构建镜像](#四构建镜像)
- [五、硬件转码](#五硬件转码)
- [六、参考来源](#七参考来源)

---

## 一、项目概览

这两份 Dockerfile 将 fnOS 的 trim.media / trim.music 应用打包为可在任意 Linux 主机上运行的独立 Docker 容器：

| 项目 | trim.media | trim.music |
|---|---|---|
| 应用 | trim.media（影视媒体库） | trim.music（音乐服务） |
| 服务端口 | 8005 | 8007 |
| 默认媒体目录 | `/vol1/1000/media` | `/vol1/1000/music` |
| 基础镜像 | debian:bookworm | debian:bookworm |
| 支持架构 | linux/amd64、linux/arm64 | linux/amd64、linux/arm64 |

---

## 二、快速部署

### 2.1 拉取镜像

```bash
# trim.media
docker pull ghcr.io/satxm/trimmedia:latest # ghcr.io
docker pull satxm/trimmedia:latest # docker hub
# trim.music
docker pull ghcr.io/satxm/trimmusic:latest # ghcr.io
docker pull satxm/trimmusic:latest # docker hub
```

### 2.2 使用 Docker Compose

**trim.media**

```yaml
services:
  trimmedia:
    image: trimmedia:latest
    container_name: trimmedia
    restart: unless-stopped
    network_mode: host
    # ports:
      # - 8005:8005
    environment:
      - PUID=${PUID:-1000}
      - GUID=${GUID:-1000}
      - MEDIA_DIRS=/vol1/1000/media
      - USER_NAME=${USER_NAME:-admin}
    devices:
      - /dev/dri:/dev/dri
    volumes:
      - /dev/dri/by-path:/dev/dri/by-path
      - <媒体目录>:/vol1/1000/media
      - <数据目录>:/vol1/@appdata/trim.media
      - <元信息目录>:/vol1/@appmeta/trim.media
```

访问 `http://<宿主机IP>:8005`。

如须映射端口，请移除 `network_mode: host` 配置，并取消 `ports` 的注释，格式为 `- <宿主机端口>:8005`。

使用 NVIDIA GPU 时改用 `--gpus all` 或 `runtime` 配置（见[第五章](#五硬件转码)）。

**trim.music**

```yaml
services:
  trimmusic:
    image: trimmusic:latest
    container_name: trimmusic
    restart: unless-stopped
    network_mode: host
    # ports:
      # - 8007:8007
    environment:
      - PUID=${PUID:-1000}
      - GUID=${GUID:-1000}
      - MEDIA_DIRS=/vol1/1000/music
      - USER_NAME=${USER_NAME:-admin}
    volumes:
      - <音乐目录>:/vol1/1000/music
      - <数据目录>:/var/apps/trim.music/var
      - <元信息目录>:/var/apps/trim.music/meta
```

访问 `http://<宿主机IP>:8007`。

如须映射端口，请移除 `network_mode: host` 配置，并取消 `ports` 的注释，格式为 `- <宿主机端口>:8007`。

### 2.3 使用 Docker 命令

**trim.media**

```bash
docker run -d --name trimmedia \
  --network host \
  -e USER_NAME=admin \
  -e PUID=1000 -e GUID=1000 \
  -e MEDIA_DIRS=/vol1/1000/media \
  -v /dev/dri/by-path:/dev/dri/by-path \
  -v <媒体目录>:/vol1/1000/media \
  -v <数据目录>:/vol1/@appdata/trim.media \
  -v <元信息目录>:/vol1/@appmeta/trim.media \
  --device /dev/dri:/dev/dri \
  --restart unless-stopped \
  trimmedia:latest
```

访问 `http://<宿主机IP>:8005`。

不使用 Host 模式时需映射端口，将 `--network host` 替换为 `-p <宿主机端口>:8005`，访问 `http://<宿主机IP>:<宿主机端口>`。

**trim.music**

```bash
docker run -d --name trimmusic \
  --network host \
  -e USER_NAME=admin \
  -e PUID=1000 -e GUID=1000 \
  -e MEDIA_DIRS=/vol1/1000/music \
  -v <音乐目录>:/vol1/1000/music \
  -v <数据目录>:/var/apps/trim.music/var \
  -v <元信息目录>:/var/apps/trim.music/meta \
  --restart unless-stopped \
  trimmusic:latest
```

访问 `http://<宿主机IP>:8007`。

不使用 Host 模式时需映射端口，将 `--network host` 替换为 `-p <宿主机端口>:8007` ，访问 `http://<宿主机IP>:<宿主机端口>`。

### 2.4 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `MEDIA_DIRS` | media: `/vol1/1000/media` <br> music: `/vol1/1000/music` | 媒体目录，多个用英文冒号 `:` 分隔 |
| `USER_NAME` | `admin` | 初始化管理员用户名 |
| `PUID` | `1000` | 媒体目录属主 UID |
| `GUID` | `1000` | 媒体目录属组 GID |
| `LOG_LEVEL` | `info` | 日志级别（trim.media 主程序使用），已内置 |
| `LD_LIBRARY_PATH` | `/usr/trim/lib:/usr/trim/lib/mediasrv/lib` | 动态库路径，已内置，一般无需改动 |

### 2.5 目录说明

| 目录 | 用途 |
|---|---|
| media: `/vol1/1000/media` <br> music: `/vol1/1000/music` | 你的实际媒体文件 <br> **不要挂载不希望被改属主的目录** |
| media: `/vol1/@appdata/trim.media` | 数据库（trimmedia.db）、应用数据 |
| media: `/vol1/@appmeta/trim.media` | 海报、元数据、缓存 |
| music: `/var/apps/trim.music/var` | 数据库（music.db）等 |
| music: `/var/apps/trim.music/meta` | 音乐元数据 |

---

## 三、配置说明

### 3.1 网络模式

- **Host 模式（推荐）**：使用 `network_mode: host` 或 `--network host`。
  - 优点：无需手动映射端口，容器直接使用宿主机网络，性能更好。
- **桥接模式**：如须映射端口，请移除 `network_mode: host` 或 `--network host` 配置，使用 `ports` 或 `-p` 配置。

### 3.2 登录凭据

- 默认用户名：`admin`
- 默认密码：`123456`
- 修改用户名：可以通过环境变量 `USER_NAME` 进行修改，但默认密码保持不变。

### 3.3 硬件映射

- `--device /dev/dri:/dev/dri`：显卡设备映射，将宿主机上的 `/dev/dri` 整个目录挂载到容器内的相同路径。
- `-v /dev/dri/by-path:/dev/dri/by-path`：必须映射，`by-path` 目录包含了通过系统总线路径（如 PCI 总线）链接到实际 DRI 设备的符号链接。
- 使用 NVIDIA GPU 时改用 `runtime` 或 `--gpus all` 配置（见[第五章](#五硬件转码)）。

---

## 四、构建镜像

### 4.1 一键构建

一键构建 Dockerfile 在 `one-click` 目录，无需额外准备文件。

```bash
# 跨架构构建基础
docker run --privileged --rm tonistiigi/binfmt --install arm64

# 构建指定架构（例如 amd64 / arm64）
#trim.media
docker build --platform linux/amd64 --no-cache -t trimmedia:amd64 .
docker build --platform linux/arm64 --no-cache -t trimmedia:arm64 .

#trim.music
docker build --platform linux/amd64 --no-cache -t trimmusic:amd64 .
docker build --platform linux/arm64 --no-cache -t trimmusic:arm64 .

# 构建混合架构
#trim.media
docker build --platform linux/amd64,linux/arm64 -t trimmedia:latest .
#trim.music
docker build --platform linux/amd64,linux/arm64 -t trimmusic:latest .
```

### 4.2 文件构建

使用 `mediasrv\mediasrv.sh` 生成 `mediasrv-amd64.tgz` 和 `mediasrv-amd64.tgz` 文件。
使用 `trim.media\trim-media.sh` 生成 `trim.media-amd64.tgz` 和 `trim.media-arm64.tgz` 文件。
使用 `trim.music\trim-music.sh` 生成 `trim.music-amd64.tgz` 和 `trim.music-arm64.tgz` 文件。

将上述 tgz 文件及对应的 `Dockerfile` 放在同一目录下，构建命令同[4.1 一键构建](#41-一键构建)。
预生成 tgz 文件构建，可节省构建时所用时间及磁盘空间。

---

## 五、硬件转码

### 5.1 镜像内置的加速栈是 VA-API / OpenCL

镜像内安装的是 `libva2`、`va-driver-all`、`mesa-va-drivers`、`mesa-opencl-icd`、`intel-opencl-icd`（仅 amd64）等，即镜像开箱即用的硬件加速路线是：

- **Intel 核显**：`--device /dev/dri:/dev/dri` 透传渲染节点，VA-API（iHD/i965）+ Intel OpenCL；
- **AMD 显卡**：同样透传 `/dev/dri`，走 mesa VA-API（radeonsi）。

这条路线**不需要** NVIDIA 驱动，可直接跳过下方 NVIDIA 相关步骤（NVIDIA 驱动本身的安装请参考 NVIDIA 官方文档）。

### 5.2 NVIDIA 是 NVDEC/NVENC，不是 VA-API

NVIDIA 卡的硬件编解码接口是 NVDEC/NVENC（经 CUDA/NVENC SDK），mesa 的 VA-API 驱动不驱动 NVIDIA 专有卡。

1. **安装 NVIDIA Container Toolkit（GPU 透传必需）**

```bash
# 添加 NVIDIA 官方仓库后安装（仓库配置见 NVIDIA 官方文档）
sudo apt install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

验证容器内可见 GPU，即`nvidia-smi` 正常输出显卡信息：

```bash
docker run --rm --gpus all debian:bookworm nvidia-smi
```

2. **运行容器时加 GPU 参数**

```bash
docker run -d --name trimmedia \
  --runtime=nvidia \
  -e NVIDIA_VISIBLE_DEVICES=all \
  -e NVIDIA_DRIVER_CAPABILITIES=all \
  ···
```

```yaml
services:
  trimmedia:
    runtime: nvidia
    environment:
      - NVIDIA_VISIBLE_DEVICES=all
      - NVIDIA_DRIVER_CAPABILITIES=all
```

`NVIDIA_DRIVER_CAPABILITIES` 必须包含 `video`（NVDEC/NVENC 库）与 `compute`，否则容器内只有 nvidia-smi 而没有编解码能力。

**`NVIDIA_DRIVER_CAPABILITIES` 可选值**（由 NVIDIA Container Toolkit 识别，控制注入容器的驱动组件，多个值用英文逗号分隔、不含空格）：

| 值 | 说明 |
|---|---|
| `compute` | CUDA、OpenCL 等计算应用所需 |
| `video` | 视频编解码（NVENC/NVDEC，Video Codec SDK）所需 |
| `graphics` | OpenGL、Vulkan 等图形应用所需 |
| `utility` | `nvidia-smi`、NVML 等工具所需 |
| `compat32` | 运行 32 位应用所需 |
| `display` | X11 显示所需 |
| `all` | 启用全部驱动能力 |

---

## 六、参考来源

- [飞牛影视独立化Docker镜像](https://www.nodeseek.com/post-604506-1)（需梯子）
- [docker中运行飞牛影视](https://qs100371.top/post/docker-zhong-yun-xing-fei-niu-ying-shi/)
- [YYYYYuanZi/fn-docker](https://github.com/YYYYYuanZi/fn-docker)
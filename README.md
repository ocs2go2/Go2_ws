# Go2 OCS2 보행 플랫폼

Unitree Go2를 OCS2 MPC와 WBC(whole-body control)로 걷게 하는 ROS 2 Humble 작업 공간입니다.
같은 제어기로 MuJoCo 시뮬레이션과 실물 로봇을 돌립니다. 모드는 두 가지입니다.

- **blind**: 지형 정보 없이 걷습니다.
- **perceptive**: L1 LiDAR로 만든 지형 지도를 보고 발 디딜 곳을 고릅니다.

이 `main`은 **2026-12-17 실물 상태**(태그 `platform-20261217`)에 2026-12-31의 제어기 수정 두 가지(관절 토크 계산이 실패했을 때의 처리, 종료할 때 MPC 스레드 정리)를 더한 것입니다.
수정 두 가지는 로봇에 실린 Jetson으로 실물을 걸어 확인했고, 연구실 PC로는 아직 걸어 보지 않았습니다.
연구 중인 기능은 `exp/*` 브랜치에 있고, `main`에는 실물에서 확인한 상태만 올립니다.

## 구성

| 폴더 | 내용 |
|---|---|
| `quadruped_ros2_control/` | 제어기 `ocs2_quadruped_controller`, Go2 모델과 설정(실물 프로필 `config/real`), MuJoCo·실물 하드웨어 플러그인, 키보드·리모컨 입력, 실험 스크립트 |
| `ocs2_ros2/` | OCS2. MPC 풀이기와 평면 분할(`plane_segmentation_ros2`) 포함 |
| `unitree_sdk2/` | Unitree 저수준 SDK. 하드웨어 플러그인이 씁니다 |
| `unitree_ros2/` | Unitree 메시지(`unitree_go`, `unitree_hg`, `unitree_api`) |
| `unitree_mujoco/` | MuJoCo 시뮬레이터. 통신 지연 모델과 실험 장면 포함 |
| `elevation_mapping_cupy/`, `ros2_numpy/` | 지형 지도(upstream 그대로). perceptive 실물에만 필요합니다 |
| `setupguide.md` | 시뮬레이션 환경 상세 안내(DDS 라이브러리 충돌, 해결한 문제들) |

## 받기

```bash
git clone --recurse-submodules https://github.com/ocs2go2/Go2_ws.git ~/GO2_ws
```

- 위치는 반드시 `~/GO2_ws`입니다. 하드웨어 플러그인의 CMakeLists와 `mujoco.launch.py`가 이 경로를 씁니다.
  다른 곳에 받았다면 `ln -s <받은 위치> ~/GO2_ws`로 연결합니다.
- 모든 저장소가 비공개입니다. GitHub `ocs2go2` 조직의 읽기 권한이 필요합니다.
- 이미 받은 작업 공간은 `git submodule update --init --recursive`로 하위 저장소를 맞춥니다.

## 빌드

Ubuntu 22.04, ROS 2 Humble 기준이며 처음 한 번 순서대로 합니다.
아래 명령은 연구 PC의 빌드 기록에서 옮긴 것입니다. 0, 1, 2단계는 2026-12-31에 빈 Ubuntu 22.04(Docker)에서 확인했고, 4단계는 필요한 apt 패키지가 빠지지 않는 것까지 확인했습니다.
막히면 `setupguide.md`의 "해결한 문제들"을 먼저 보세요.

**0. 준비** (새로 설치한 시스템에서 한 번)

```bash
sudo apt install ros-dev-tools ros-humble-rosidl-generator-dds-idl
sudo rosdep init && rosdep update
```

두 번째 패키지는 2단계에 필요한데 `rosdep`이 찾아 주지 않으므로 직접 깝니다.

**1. unitree_sdk2** (저장소 안에 설치)

```bash
cd ~/GO2_ws/unitree_sdk2
cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$HOME/GO2_ws/unitree_sdk2/install
cmake --build build -j2 && cmake --install build
```

**2. Unitree 메시지**

```bash
cd ~/GO2_ws/unitree_ros2
source /opt/ros/humble/setup.bash
colcon build --base-paths cyclonedds_ws/src/unitree
```

**3. MuJoCo 시뮬레이터**

MuJoCo 3.3.6을 `~/.mujoco/mujoco-3.3.6`에 풉니다. 저장소의 `simulate/mujoco` 링크는 연구실 PC 경로를 가리키므로 자기 경로로 바꿉니다(이 변경은 커밋하지 않습니다).
필요한 apt 패키지는 `unitree_mujoco/readme.md`에 있습니다.

```bash
ln -sfn ~/.mujoco/mujoco-3.3.6 ~/GO2_ws/unitree_mujoco/simulate/mujoco
cd ~/GO2_ws/unitree_mujoco/simulate
cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j2
```

**4. 제어기**

```bash
cd ~/GO2_ws
source /opt/ros/humble/setup.bash
source unitree_ros2/install/local_setup.bash
export CMAKE_PREFIX_PATH=$HOME/GO2_ws/unitree_sdk2/install:$CMAKE_PREFIX_PATH
rosdep install --from-paths ocs2_ros2 quadruped_ros2_control --ignore-src -r -y \
  --skip-keys "gz_plugin_vendor gz_sim_vendor"
CMAKE_BUILD_PARALLEL_LEVEL=2 MAKEFLAGS=-j2 colcon build --symlink-install \
  --base-paths ocs2_ros2 quadruped_ros2_control --parallel-workers 1 \
  --packages-up-to ocs2_quadruped_controller hardware_unitree_mujoco go2_description \
    keyboard_input unitree_joystick_input \
  --cmake-args -DCMAKE_BUILD_TYPE=Release
```

- `CMAKE_PREFIX_PATH` 줄을 빼면 `unitree_joystick_input`이 `unitree_sdk2`를 못 찾아 실패하고, 그 뒤 차례인 제어기도 빌드되지 않습니다.
- `-DCMAKE_BUILD_TYPE=Release`를 빼면 8개 패키지가 최적화 없이 컴파일됩니다. 그중 `convex_plane_decomposition`은 perceptive 제어기가 발판마다 쓰며, 다각형 하나를 키우는 데 0.13 ms가 아니라 14 ms가 걸립니다(연구 PC 측정).
- `--base-paths`를 빼면 `elevation_mapping_cupy` 안의 평면 분할 복사본이 먼저 잡혀 빌드가 실패합니다.
- 병렬 수를 2로 묶습니다. 메모리 16 GB PC에서 제한 없이 빌드하면 메모리가 부족해 다른 프로그램까지 종료됩니다.

**5. 지형 지도** (perceptive 실물에만)

pip(`--user`)로 `cupy-cuda12x` 13.6, `torch` 2.14+cu126, `simple-parsing`, `numpy==1.23.5`를 설치합니다.
numpy 버전을 고정하는 이유는 지형 지도 README에 있습니다.

```bash
cd ~/GO2_ws
CMAKE_BUILD_PARALLEL_LEVEL=2 colcon build --symlink-install --parallel-workers 1 \
  --base-paths elevation_mapping_cupy/elevation_mapping_cupy elevation_mapping_cupy/elevation_map_msgs \
    elevation_mapping_cupy/sensor_processing/semantic_sensor ros2_numpy
```

**6. 실물 계획 모델의 CppAD 캐시** (실물 PC에서 한 번)

실물 프로필은 별도 모델(`go2_m16p20_dx+08mm.urdf`)을 쓰며, 그 캐시가 없으면 `real.launch.py`가 시작하지 않습니다.

```bash
source ~/GO2_ws/setup_quadruped.sh
D=$(ros2 pkg prefix go2_description)/share/go2_description
ros2 run ocs2_quadruped_controller planning_model_prebuild $D/config/real/ocs2 $D/urdf/go2_m16p20_dx+08mm.urdf
ros2 run ocs2_quadruped_controller planning_model_prebuild --perceptive $D/config/real/ocs2 $D/urdf/go2_m16p20_dx+08mm.urdf
```

두 번째 줄은 perceptive용이며 약 80초 걸립니다. 캐시가 없으면 `real.launch.py`가 필요한 명령을 그대로 출력하고 멈춥니다.

## 실행

키보드(`keyboard_input`): **2** 고정 자세로 서기 → 자세가 가라앉으면 **4** OCS2 진입, **1** passive(엎드림).

### 시뮬레이션

실물 설정을 그대로 MuJoCo에서 돌립니다. 이 PC 안에서만 통신합니다(ROS domain 42, `lo`).

```bash
# 터미널 1
cd ~/GO2_ws && source quadruped_ros2_control/scripts/setup_real_sim.bash
ros2 launch ocs2_quadruped_controller real.launch.py backend:=mujoco
# 터미널 2
cd ~/GO2_ws && source quadruped_ros2_control/scripts/setup_real_sim.bash
ros2 run keyboard_input keyboard_input
```

기존 시뮬레이션 프로필(`mujoco.launch.py`)과 3-터미널 실행은 `setupguide.md`에 있습니다.

### 실물

PC를 유선(`enp52s0`)으로 로봇에 연결합니다. PC 주소는 `192.168.123.99/24`, 로봇은 `192.168.123.161`입니다.

```bash
cd ~/GO2_ws
source quadruped_ros2_control/scripts/prepare_real.bash      # 네트워크 설정 + 공식 보행 모드 해제 (sudo)
python3 quadruped_ros2_control/scripts/go2_rc_launcher.py    # Unitree 리모컨으로 시작·정지
```

- `prepare_real.bash`는 공식 보행 모드를 해제하므로 로봇이 지지를 잃을 수 있습니다. 로봇을 받치거나 엎드린 상태에서 실행합니다.
- 리모컨 조작은 바로 아래 "리모컨" 절에 있습니다.
- 키보드로 직접 띄우려면 `ros2 launch ocs2_quadruped_controller real.launch.py network_interface:=enp52s0`(perceptive는 `perceptive:=true`, 지형 지도는 따로 띄움)를 씁니다.
- 실행마다 `real_logs/<시각>/`에 기록이 남습니다(bag, `wbc_samples.csv`, `sdk_lowstate.csv` 등).
- contact band 프로필은 perceptive 실행에 `--real-arg real_config_directory:=$HOME/GO2_ws/quadruped_ros2_control/experiments/real_go2/contact_band/profile`을 붙입니다.

### 리모컨

Unitree 무선 리모컨 하나로 제어기를 켜고 끄고, 서고, 걷습니다.
`go2_rc_launcher.py`가 제어기를 시작·종료하고, 그 안에서 도는 `unitree_joystick_input`이 버튼 조합을 키보드와 같은 명령으로 바꿉니다.

**제어기 켜기·끄기** (버튼을 2초 누르고 있기)

| 리모컨 | 제어기 없음 | 제어기가 엎드려 있음(passive 3초 이상) | 서 있거나 걷는 중 |
|---|---|---|---|
| SELECT 또는 B 누름 | – | passive | **passive** |
| SELECT 2초 | blind ↔ perceptive 선택 | 다른 모드로 다시 시작 | passive(모드는 안 바뀜) |
| START 2초 | 선택한 모드로 시작 | 제어기 종료 | 거부 |

**자세와 보행**

| 리모컨 | 키보드 | 엎드림(passive) | 고정 자세로 서 있음 | OCS2 보행 중 |
|---|---|---|---|---|
| SELECT 또는 B | 1 | – | passive | passive |
| L2 + A | 2 | 일어서기 | – | stance(제자리에 서기) |
| L2 + Y | 4 | – | OCS2 진입(standing_trot) | standing_trot |
| L2 + X | 3 | – | – | trot |
| L1 + A | 15 | – | – | standing_trot_slow |
| L1 + X | 9 | – | – | static_walk(속도 × 0.4) |

**스틱**

- 왼쪽 스틱: 위아래 = 앞뒤, 좌우 = 옆걸음. 오른쪽 스틱 좌우 = 회전. 오른쪽 스틱 위아래는 쓰지 않습니다.
- 기울인 만큼 빨라집니다. 가운데(데드존 0.08 안)는 정확히 0이고, 끝까지 기울이면 최대 속도(0.5 m/s, 1.57 rad/s)입니다.
- L1 또는 R1을 누른 채 움직이면 절반 속도입니다(끝까지 기울여 0.25 m/s). static_walk에서는 0.4 × 0.5 = 0.2배가 됩니다.
- 조합 버튼을 누른 뒤에는 두 스틱을 가운데로 돌려놓을 때까지 속도가 0입니다. 시작할 때와 리모컨 신호가 0.25초 이상 끊긴 뒤에도 같습니다.

**보통 순서**

1. 로봇을 엎드린 상태로 두고 `prepare_real.bash`를 실행한 뒤 런처를 띄웁니다. perceptive로 시작하려면 `--mode perceptive`를 붙입니다.
2. **START 2초**로 제어기를 시작합니다. 터미널에 파란 **BLIND** 또는 노란 **PERCEPTIVE** 줄과 현재 상태가 나오고, 음성으로도 알려 줍니다.
3. **L2 + A**로 일어섭니다. 자세가 가라앉으면 **L2 + Y**로 OCS2에 들어갑니다(standing_trot).
   perceptive는 첫 지형 지도가 도착할 때까지("terrain map received") L2 + Y가 막혀 있습니다. 일어서기는 그 전에도 됩니다.
4. 스틱으로 움직입니다. 좁거나 불안한 곳에서는 L1 + A(standing_trot_slow), L1 + X(static_walk)나 절반 속도를 씁니다.
5. 끝낼 때는 **SELECT**(또는 B)로 엎드리고, 3초 뒤 **START 2초**로 제어기를 끕니다.
   모드를 바꾸려면 엎드린 상태에서 **SELECT 2초**를 누릅니다(다른 모드로 다시 시작).
6. 런처 터미널에서 Ctrl+C를 누르면 passive로 엎드리게 하고, 엎드릴 때까지(최대 4초) 기다린 뒤 모두 종료합니다.

**알아둘 것**

- SELECT 또는 B는 어느 상태에서든, 다른 버튼과 같이 눌러도 바로 passive입니다. 이상하면 이것부터 누르세요.
- 제어기가 떠 있을 때 길게 누르기(SELECT·START 2초)는 엎드린 뒤 3초가 지나야 받아들여집니다. 그래서 멈추려고 SELECT를 오래 눌러도 제어기가 다른 모드로 다시 시작되지 않습니다.
- 제어기가 도는 중에 리모컨 신호가 끊기면 속도 0 명령을 한 번 보냅니다. 걷기만 멈추고 passive가 되지는 않습니다.
- 다른 제어기가 이미 돌고 있으면 START가 거부됩니다. 공식 보행 모드가 켜져 있는지는 확인하지 않습니다. 시작하기 전에 `prepare_real.bash`가 `RELEASED`를 냈는지 봅니다.
- 리모컨은 조작 중에만 명령을 보내므로, 리모컨을 놓고 있을 때는 키보드도 함께 쓸 수 있습니다.
- 처음 쓰기 전에는 리모컨만 따로 확인합니다. 로봇은 엎드린 채 공식 모드를 해제하고, 제어기 없이 `ros2 launch unitree_joystick_input joystick.launch.py`를 띄웁니다.
  `ros2 topic echo /control_input`으로 모든 조합, 두 스틱, 리모컨 끄기를 봅니다.
  로봇 펌웨어도 같은 리모컨을 읽으므로, 끝나고 `ros2 run hardware_unitree_mujoco go2_mode_check enp52s0`가 여전히 RELEASED인지 확인합니다.
- 로봇 없이 연습하려면 `--backend mujoco`를 붙입니다. 실물 설정으로 MuJoCo에서 돌고, 리모컨 대신 `/unitree_rc/fake_input`(`sensor_msgs/Joy`)을 읽습니다.

## 실물에서 알아둘 것

- 실물 계획 모델은 연구실 Go2를 직접 재서 맞춘 것입니다(16.2 kg, 무게중심이 기본 URDF보다 8 mm 앞). 다른 개체는 `experiments/real_go2/com_fit`으로 다시 확인합니다.
- 관절 토크 계산이 20 ms 넘게 이어서 실패하면 제어기가 토크를 끊고 관절에 제동만 걸어 로봇이 주저앉습니다. 터미널에 `hierarchical torque solve failed`가 나오고, L2 + Y로 다시 들어가야 풀립니다.
  이 동작은 시뮬레이션에서만 확인했습니다. 2026-12-31에 로봇에 실린 Jetson으로 0.5 m/s 가까이 걷는 동안에는 계산 실패가 없었고, 세게 미는 시험은 아직 하지 않았습니다. 그전 제어기는 계산에 실패하면 엉뚱한 토크를 냈습니다.
- **contact band 프로필**(늦은 접지 탐색, 접지 시간 band)은 2026-12-21에 실물에서 처음 비교했고, 아직 시험 중입니다.
  늦은 접지는 접촉 추정기와 같은 22 N 기준으로 판정합니다(`lateTouchForce 0`). 전에는 18 N이었지만, 2026-12-21에 발이 공중에 있을 때도 센서가 14–21 N을 읽어 쓸 수 없게 됐습니다.
  공중에서 읽는 값은 날마다 다르므로(12-13·14에는 11–15 N) 실물 시험 전에 확인합니다. 시뮬레이션 실험의 5 N은 실물에 쓰면 안 됩니다. 늦은 접지 탐색 속도는 0.4 m/s입니다.
- 지형 지도의 평면 분할은 상자 모서리 양쪽에서 약 10 cm 안쪽에서 끝납니다(2026-12-21 실물 기록 측정). 폭 12 cm 안팎의 좁은 디딤돌은 디딜 평면이 남지 않습니다.
- perceptive 실행은 제어 PC 성능에 민감합니다. PC가 저전력 모드거나 과열되면 MPC가 느려져 명령이 끊깁니다. 전원 모드를 성능 쪽에 두세요.
- 실물 제어 중에는 같은 PC에서 시뮬레이션 실험 스크립트를 돌리지 마세요. 정리 단계가 프로세스 이름으로 `ros2_control_node`까지 종료합니다.

## 문서

| 무엇 | 어디 |
|---|---|
| 실물 프로필, 진단 기록, 워치독 | `quadruped_ros2_control/descriptions/unitree/go2_description/config/real/README.md` |
| 리모컨 조작 | `quadruped_ros2_control/commands/unitree_joystick_input/README.md` |
| 지형 지도(L1 LiDAR, elevation_mapping_cupy) | `quadruped_ros2_control/experiments/real_go2/terrain_mapping/README.md` |
| contact band 프로필 | `quadruped_ros2_control/experiments/real_go2/contact_band/make_profile.py` |
| 시뮬레이션 실험 | `quadruped_ros2_control/experiments/README.md` |
| 시뮬레이션 환경, DDS 문제 해결 | `setupguide.md` |

## 버전과 브랜치

| 이름 | 내용 |
|---|---|
| `main` | 12-17 실물 상태(태그 `platform-20261217`) + 문서 정리(이 README, 하위 저장소 등록, 경로 정리) + 2026-12-31 제어기 수정 두 가지 |
| 태그 `real-20261214-before-band` | contact band 이전 실물 상태(이전 `main`) |
| `dev` 브랜치 | 실물 실험에 쓰는 최신 상태. 실물에서 확인되면 `main`으로 올립니다(2026-12-31까지 이름은 `real`) |
| `jetson` 브랜치 | 로봇에 실린 Jetson(ARM64)용. `dev`에 빌드 수정(HPIPM, qpOASES)과 Jetson 기본값을 더한 것입니다. `dev`의 변경은 이 브랜치로 합치고, 반대로는 PC에서도 쓸 수정만 골라 옮깁니다. 설치 순서는 이 브랜치의 README에 있습니다 |
| `exp/*` 브랜치 | 연구 중인 작업 |

평소 작업은 `exp/*` 브랜치에서 합니다. `upload_git.bash`는 작업 공간의 현재 브랜치 이름으로 모든 저장소를 올리고, `main`에서는 실행을 거부합니다.
`main`은 실물에서 확인한 상태만, 기존 이력 위로 앞으로만 옮깁니다(force push 금지).

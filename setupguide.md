# Unitree MuJoCo + ROS 2 시뮬레이션 환경 가이드

> **시뮬레이션용 문서다(2026년 5월 작성). 빌드와 실물 실행은 [README.md](README.md)를 따른다.**
> 아래 빌드 명령에는 메모리 부족을 막는 병렬 수 제한과 `unitree_sdk2`, Unitree 메시지 빌드가 없다. 환경 스크립트 예시는 zsh용이지만 지금 `setup_quadruped.sh`는 bash용이다.
> 지금도 쓰는 부분은 기존 시뮬레이션 실행 방법과 DDS 문제 해결(6, 7절)이다.

이 문서는 두 가지 워크플로우를 다룬다:
- **워크플로우 A — `unitree_ros2` 직접 CycloneDDS**: 시뮬레이터와 ROS2 노드가 같은 CycloneDDS로 직접 통신 (`stand_go2`, `read_motion_state`, `ros2 topic hz` 등)
- **워크플로우 B — `quadruped_ros2_control` OCS2 FastDDS**: `hardware_unitree_mujoco` 플러그인이 unitree_sdk2(CycloneDDS 0.10.2) ↔ ROS2(FastDDS) 브릿지 역할. OCS2 MPC 컨트롤러로 로봇 제어

두 워크플로우는 **같은 터미널에서 동시 사용 불가** (DDS RMW가 상충). 각 워크플로우마다 전용 setup 스크립트를 source한다.

---

## 1. 내 환경 설정

| 항목 | 설정 |
|------|------|
| ROS 2 | Humble (README의 Foxy 대신) |
| unitree_sdk2 | `~/GO2_ws/unitree_sdk2/install`에 설치 (`-DCMAKE_INSTALL_PREFIX` 사용) |
| MuJoCo 3.3.6 | `~/.mujoco/mujoco-3.3.6`에 설치, `simulate/mujoco`로 심볼릭 링크 |
| CycloneDDS | Humble 기본 패키지 사용 (Foxy처럼 별도 소스 빌드 불필요) |
| ocs2_ros2 | `~/GO2_ws/ocs2_ros2` 클론, 서브모듈 포함, `~/GO2_ws/src/ocs2_ros2`로 심볼릭 링크 |
| quadruped_ros2_control | `~/GO2_ws/quadruped_ros2_control` (humble-dev 브랜치), `~/GO2_ws/src/`로 심볼릭 링크 |
| Pinocchio | `ros-humble-pinocchio 3.9.0` (apt로 자동 설치, rosdep이 처리) |

### 수정한 CMakeLists.txt 파일들

SDK 경로(`~/GO2_ws/unitree_sdk2/install`)와 MuJoCo 심볼릭 링크를 인식하도록 수정:
- `unitree_mujoco/simulate/CMakeLists.txt`
- `unitree_mujoco/example/cpp/CMakeLists.txt`
- `unitree_mujoco/example/ros2/CMakeLists.txt`
- `quadruped_ros2_control/hardwares/hardware_unitree_mujoco/CMakeLists.txt` — `CMAKE_PREFIX_PATH` + `INSTALL_RPATH` + `-Wl,--disable-new-dtags` (6절 참고)

### 네트워크 스크립트 (수동 작성)

**`unitree_ros2/setup_local.sh`** - 워크플로우 A 시뮬레이션용:
```bash
source /opt/ros/humble/setup.zsh
source $HOME/GO2_ws/unitree_ros2/install/local_setup.zsh
export ROS_DOMAIN_ID=1
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
export CYCLONEDDS_URI='<CycloneDDS><Domain><General><Interfaces>
    <NetworkInterface name="lo" priority="default" multicast="default" />
</Interfaces></General></Domain></CycloneDDS>'
```

**`unitree_ros2/setup.sh`** - 워크플로우 A 실제 로봇용:
```bash
source /opt/ros/humble/setup.zsh
source $HOME/GO2_ws/unitree_ros2/install/local_setup.zsh
export ROS_DOMAIN_ID=0
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
export CYCLONEDDS_URI='<CycloneDDS><Domain><General><Interfaces>
    <NetworkInterface name="enp3s0" priority="default" multicast="default" />
</Interfaces></General></Domain></CycloneDDS>'
```

**`GO2_ws/setup_quadruped.sh`** - 워크플로우 B 시뮬레이션용 (FastDDS):
```bash
source /opt/ros/humble/setup.zsh
source $HOME/GO2_ws/unitree_ros2/install/local_setup.zsh
source $HOME/GO2_ws/install/local_setup.zsh
export ROS_DOMAIN_ID=1
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
unset CYCLONEDDS_URI
```

> 두 번째 `source` 라인은 원본 Foxy 환경의 `cyclonedds_ws/install/setup.bash`를 대체한다.
> Humble에서는 CycloneDDS를 소스 빌드하지 않으므로 `cyclonedds_ws/install/`이 존재하지 않고,
> `unitree_go`, `unitree_hg`, `unitree_api` 패키지는 `unitree_ros2/install/`에 빌드된다.
> 이 라인이 없으면 ROS2 노드 실행 시 `libunitree_go__rosidl_typesupport_cpp.so: cannot open` 에러가 발생한다.

---

## 2. setup.zsh vs local_setup.zsh (colcon build 자동생성)

`colcon build`를 실행하면 `install/` 폴더에 자동 생성되는 파일들:

| 파일 | ROS2 Humble 포함 | 현재 워크스페이스 포함 | 용도 |
|------|:-:|:-:|------|
| `setup.zsh` | O (체인) | O | 터미널 새로 열었을 때 이것만 실행하면 끝 |
| `local_setup.zsh` | X | O | ROS2가 이미 source된 상태에서 추가로 실행 |

**`setup.zsh`의 동작 원리** - 빌드 시점에 source 되어있던 환경을 기억:
```bash
# setup.zsh 내부:
COLCON_CURRENT_PREFIX="/opt/ros/humble"                       # 1단계: ROS2
source "$COLCON_CURRENT_PREFIX/local_setup.zsh"
COLCON_CURRENT_PREFIX="현재 install 경로"                       # 2단계: 현재 워크스페이스
source "$COLCON_CURRENT_PREFIX/local_setup.zsh"
```

**결론:** `source install/setup.zsh` 하나 = `source /opt/ros/humble/setup.zsh` + `source install/local_setup.zsh`

여러 워크스페이스를 체인할 때는 **ROS2를 딱 한 번만 초기화**하기 위해 두 번째부터는 `local_setup.zsh`를 쓴다. `setup_quadruped.sh`가 이 패턴이다.

---

## 3. 실행 방법 A — unitree_ros2 직접 CycloneDDS 워크플로우

### DDS 라이브러리 충돌 주의

ROS2를 source하면 `LD_LIBRARY_PATH`에 시스템 DDS(`libddsc.so.0`)가 추가되어, unitree_sdk2 내장 DDS(`libddscxx.so.0`)와 버전이 충돌 → **메모리 크래시(core dump)** 발생.

**따라서 시뮬레이터와 ROS2 노드는 반드시 별도 터미널에서 실행해야 한다.**

### 터미널 1: MuJoCo 시뮬레이터 (ROS2 source 금지)

```bash
cd ~/GO2_ws/unitree_mujoco/simulate/build
./unitree_mujoco -r go2 -s scene_terrain.xml
```

### 터미널 2: ROS2 노드

```bash
# ROS2 + DDS + unitree 메시지 패키지 환경 설정 (한 번에 끝)
source ~/GO2_ws/unitree_ros2/setup_local.sh

# 토픽 확인
ros2 topic list
ros2 topic hz /sportmodestate

# 예제 실행
./install/unitree_ros2_example/bin/read_motion_state
```

> `setup_local.sh` 내부에서 `/opt/ros/humble/setup.zsh`와 `unitree_ros2/install/local_setup.zsh`를 순차로 source하므로,
> 터미널에서는 이 스크립트 한 번만 실행하면 된다.
> (내부에서 `setup.zsh`가 아닌 `local_setup.zsh`를 쓰는 이유는 ROS2 이중 source 방지.)

---

## 4. Unitree DDS 토픽 네이밍 규칙

### 접두어

| 접두어 | 의미 | 주파수 | 용도 |
|--------|------|--------|------|
| `rt/` | Real-Time | ~500Hz | 실시간 제어 |
| `lf/` | Low Frequency | ~50Hz | 모니터링/로깅 |
| (없음) | rt와 동일 | ~500Hz | 제어 |

### 주요 토픽

| 토픽 | 메시지 타입 | 방향 | 설명 |
|------|------------|------|------|
| `sportmodestate` | SportModeState | Sub | 로봇 위치, 속도, 발 위치 (고주파) |
| `lf/sportmodestate` | SportModeState | Sub | 위와 동일 (저주파, 모니터링용) |
| `lowstate` | LowState | Sub | 모터 상태, IMU, 배터리 등 |
| `lowcmd` | LowCmd | Pub | 모터 위치/속도/토크 제어 명령 |
| `/api/sport/request` | Request | Pub | 고수준 동작 명령 (SportClient 사용) |

### 시뮬레이터(mujoco) vs 실제 로봇 차이

| 토픽 | 시뮬레이터 | 실제 로봇 |
|------|:-:|:-:|
| `sportmodestate` (고주파) | O | O |
| `lf/sportmodestate` (저주파) | **X** | O |
| `lowstate` | O | O |
| `lf/lowstate` | **X** | O |

> **시뮬레이터는 `lf/` 토픽을 publish하지 않는다.**
> `read_motion_state.cpp`는 기본적으로 `lf/sportmodestate`를 구독하므로,
> 시뮬레이션에서 사용하려면 `HIGH_FREQ = true`로 변경 후 재빌드해야 한다.

---

구

### 빌드 준비 (한 번만)

```bash
# 1) 콜콘 워크스페이스 src/ 구성 (심볼릭 링크)
mkdir -p ~/GO2_ws/src
cd ~/GO2_ws/src
ln -sf ../ocs2_ros2 .
ln -sf ../quadruped_ros2_control .

# 2) ocs2_ros2 서브모듈 초기화
cd ~/GO2_ws/ocs2_ros2
git submodule update --init --recursive

# 3) Gazebo Harmonic 패키지 제외 (Mujoco 타겟에는 불필요, Humble rosdep 키 미해결)
touch ~/GO2_ws/quadruped_ros2_control/hardwares/gz_quadruped_hardware/COLCON_IGNORE

# 4) rosdep으로 의존성 자동 설치 (ros-humble-pinocchio, ros2-control, grid-map 등)
cd ~/GO2_ws
source /opt/ros/humble/setup.bash
rosdep install --from-paths src --ignore-src -r -y --skip-keys "gz_plugin_vendor gz_sim_vendor"

# 5) 타겟 빌드 (최초 ~5분)
colcon build --packages-up-to ocs2_quadruped_controller hardware_unitree_mujoco go2_description keyboard_input --symlink-install
```

### 3-터미널 실행

**터미널 1 — MuJoCo 시뮬레이터 (ROS2 source 금지, 워크플로우 A와 동일)**
```bash
cd ~/GO2_ws/unitree_mujoco/simulate/build
./unitree_mujoco -r go2
```

**터미널 2 — OCS2 컨트롤러 (FastDDS)**
```bash
source ~/GO2_ws/setup_quadruped.sh
ros2 launch ocs2_quadruped_controller mujoco.launch.py pkg_description:=go2_description
```
> **첫 실행은 CppAD 공유 라이브러리 12개를 컴파일 (~40초)** — `spawner` 타임아웃 에러가 정상적으로 발생한다.
> Ctrl+C 후 **두 번째 실행**부터는 캐시된 `.so`를 즉시 로드하여 정상 동작한다.
> 캐시 위치: `~/ocs2_cpp_ad/go2/*/cppad_generated/*_lib.so`.

**터미널 3 — 키보드 입력**
```bash
source ~/GO2_ws/setup_quadruped.sh
ros2 run keyboard_input keyboard_input
```

### 키보드 조작

| 키 | 동작 |
|----|------|
| `1` | Passive 모드 (모터 전원 해제) |
| `2` | OCS2 MPC + stance (일어서서 가만히) |
| `3` | trot |
| `4` | standing_trot |
| `5` | flying_trot |
| `W/A/S/D`, `I/K/J/L` | 이동 및 회전 명령 |

키보드 입력은 ROS2 토픽으로 상태 머신 명령만 보내므로 Mujoco / Gazebo 워크플로우 공통.

### Gazebo Harmonic 실행 (실험적 — 로봇 안정성 튜닝 미흡)

Gazebo 경로는 2025-02에 추가된 실험적 지원이며, OCS2 튜닝이 Mujoco 기준이라 **현재 stance 유지 시 넘어지는 현상** 있음 (7절 참고). 환경/센서 시뮬 테스트용으로만 권장, 기본 locomotion 개발은 Mujoco 권장.

#### 추가 빌드 (한 번만)

```bash
# gz_quadruped_hardware의 COLCON_IGNORE가 있다면 제거 후
cd ~/GO2_ws
source /opt/ros/humble/setup.bash
colcon build --packages-up-to gz_quadruped_hardware gz_quadruped_playground --symlink-install
```

> `gz_quadruped_hardware/package.xml`이 `gz_sim_vendor` / `gz_plugin_vendor`(Jazzy/Rolling 전용) 의존성을 선언하지만 Humble rosdep DB엔 없어서 `rosdep install --skip-keys "gz_plugin_vendor gz_sim_vendor"`로 회피. CMake는 시스템의 `libgz-sim8-dev`를 `find_package(gz-sim8)`로 자동 감지하므로 실제 빌드엔 vendor 패키지 불필요.

#### 전제조건

- `gz-harmonic` apt 패키지 설치됨 (`sudo apt install gz-harmonic`)
- `ros-humble-ros-gzharmonic` 설치됨 (`ros_gz_sim`, `ros_gz_bridge` 제공)

#### 실행 (2 터미널 — Gazebo는 launch가 시뮬레이터까지 띄움)

**터미널 1 — Gazebo + OCS2 컨트롤러 일체**
```bash
source ~/GO2_ws/setup_quadruped.sh
ros2 launch ocs2_quadruped_controller gazebo.launch.py pkg_description:=go2_description height:=0.32
```
> 기본 `height:=0.5`는 Go2에 너무 높아 자유낙하로 엎어짐. **`height:=0.32`**로 바닥 근처 스폰.
> Gazebo 시뮬레이터(`gz sim`)가 함께 뜨고 `gz_quadruped_hardware` 시스템 플러그인이 내부 controller_manager를 기동.

**터미널 2 — 키보드 입력 (Mujoco 때와 동일)**
```bash
source ~/GO2_ws/setup_quadruped.sh
ros2 run keyboard_input keyboard_input
```

**주의:** Gazebo GUI가 뜨자마자 **1~2초 안에 `2` 키** 입력. passive 상태로 오래 두면 로봇이 바닥에 쓰러져 MPC 복구 불가.

#### Gazebo world 변경

[gz_quadruped_playground/worlds/](quadruped_ros2_control/libraries/gz_quadruped_playground/worlds/)에 `default.sdf`, `baylands.sdf`, `warehouse.sdf` 제공. 런치 인자로 선택:
```bash
ros2 launch ocs2_quadruped_controller gazebo.launch.py pkg_description:=go2_description height:=0.32 world:=warehouse
```

---

## 6. DT_RPATH 외과 수술 — CycloneDDS 버전 충돌 해결

### 증상

`hardware_unitree_mujoco` 플러그인 로드 직후 `ros2_control_node` 크래시:
```
[ros2_control_node-3] free(): invalid pointer
[ros2_control_node-3] Aborted
# stack trace: dds::topic::Topic<LowCmd_>::operator=(&&) → shared_ptr 소멸자 → __libc_free
```

### 원인

두 개의 **같은 SONAME, 다른 ABI**의 CycloneDDS가 한 프로세스에 로드:

| 위치 | 버전 | 출처 |
|------|-----|------|
| `~/GO2_ws/unitree_sdk2/install/lib/libddsc.so.0` | **0.10.2** | unitree_sdk2 소스 빌드 시 번들된 CycloneDDS |
| `/opt/ros/humble/lib/x86_64-linux-gnu/libddsc.so.0.10.5` | **0.10.5** | `ros-humble-cyclonedds` apt 패키지 |

`/opt/ros/humble/setup.zsh`를 source하면 `LD_LIBRARY_PATH`에 `/opt/ros/humble/lib`가 들어간다. 기본 빌드는 `DT_RUNPATH`를 쓰는데 이건 **`LD_LIBRARY_PATH`보다 나중에** 탐색됨 → 시스템 0.10.5가 이김. `libunitree_sdk2.a`는 0.10.2 헤더로 컴파일된 템플릿 코드를 포함하므로 런타임에 0.10.5와 ABI 불일치 → `shared_ptr` 소멸자에서 잘못된 메모리 해제.

### 왜 cyclonedds 제거(apt remove)는 하지 말아야 하는가

README.md가 제시하는 해결책 중 하나는 `ros-humble-rmw-cyclonedds-cpp`와 `ros-humble-cyclonedds`를 제거하는 것이지만, **우리 환경에서는 과도한 조치**다:
- 시뮬레이터는 CycloneDDS 0.10.2로 퍼블리시
- 워크플로우 A (`stand_go2`, `read_motion_state`, `ros2 topic hz /sportmodestate`)는 **ROS2에서 CycloneDDS RMW로** 시뮬레이터와 직접 DDS wire 통신
- cyclonedds 제거 시 워크플로우 A 전체가 깨짐 (FastDDS ↔ CycloneDDS는 wire 호환 X)

### 외과 수술 — DT_RPATH 강제

`DT_RPATH` (구식 태그)는 **`LD_LIBRARY_PATH`보다 먼저** 탐색됨. `hardware_unitree_mujoco.so` 하나만 DT_RPATH를 박으면:
- 해당 `.so` 로드 시엔 unitree_sdk2의 0.10.2가 강제로 먼저 로드됨
- 시스템 cyclonedds는 그대로 보존 → 워크플로우 A 영향 없음

`quadruped_ros2_control/hardwares/hardware_unitree_mujoco/CMakeLists.txt`에 추가:
```cmake
target_link_libraries(${PROJECT_NAME} unitree_sdk2)
set_target_properties(${PROJECT_NAME} PROPERTIES
        INSTALL_RPATH "${HOME_DIR}/GO2_ws/unitree_sdk2/install/lib"
        BUILD_WITH_INSTALL_RPATH TRUE
)
# DT_RPATH is searched BEFORE LD_LIBRARY_PATH; DT_RUNPATH is searched AFTER.
target_link_options(${PROJECT_NAME} PRIVATE "-Wl,--disable-new-dtags")
```

### 검증

```bash
readelf -d ~/GO2_ws/install/hardware_unitree_mujoco/lib/libhardware_unitree_mujoco.so | grep -E "RPATH|RUNPATH"
# 기대: RPATH  (RUNPATH가 아닌 RPATH)
# 경로: ~/GO2_ws/unitree_sdk2/install/lib
```

### 임시 검증용 우회 방법 (참고)

소스 수정 전에 가설 검증용으로 썼던 임시 방법 — 더 이상 필요 없지만 기록:
```bash
export LD_PRELOAD="$HOME/GO2_ws/unitree_sdk2/install/lib/libddsc.so.0:$HOME/GO2_ws/unitree_sdk2/install/lib/libddscxx.so.0"
```
이걸 terminal 2 환경변수에 넣으면 unitree_sdk2 0.10.2가 선점됨. DT_RPATH 패치 이후엔 불필요.

---

## 7. 해결한 문제들

### `ros2 run` 시 `No executable found`

**원인:** `unitree_ros2/example/src/CMakeLists.txt`의 `install(TARGETS ... DESTINATION)` 에서 DESTINATION이 비어있음.
`ros2 run`은 `lib/${PROJECT_NAME}/` 디렉토리에서 실행파일을 찾는데, 빈 DESTINATION으로 인해 `bin/`에만 설치됨.

**해결:**
```cmake
install(TARGETS ... DESTINATION lib/${PROJECT_NAME})
```
수정 후 `colcon build --packages-select unitree_ros2_example` 재빌드.

### `read_motion_state` 데이터 수신 안 됨

**원인:** 토픽 이름 불일치 - 시뮬레이터는 `sportmodestate`에 publish, 코드는 `lf/sportmodestate`를 구독.

**해결:** `read_motion_state.cpp`에서 `constexpr bool HIGH_FREQ = true;`로 변경 후 재빌드.

### ROS2 source 후 mujoco 크래시 (`corrupted size vs. prev_size`)

**원인:** ROS2 Humble의 `libddsc.so.0`과 unitree_sdk2의 `libddscxx.so.0`이 서로 다른 버전의 CycloneDDS → 메모리 충돌.

**해결:** 시뮬레이터 터미널에서 ROS2를 절대 source하지 않고, 별도 터미널에서 실행.

### `hardware_unitree_mujoco` 빌드 시 `unitree_sdk2` 못 찾음

**원인:** unitree_sdk2가 `~/GO2_ws/unitree_sdk2/install`(비표준 경로)에 설치되어 CMake의 `find_package(unitree_sdk2)`가 실패.

**해결:** `hardware_unitree_mujoco/CMakeLists.txt`에 `unitree_mujoco`의 다른 CMakeLists와 동일한 패턴으로 경로 힌트 추가:
```cmake
set(HOME_DIR $ENV{HOME})
list(APPEND CMAKE_PREFIX_PATH "${HOME_DIR}/GO2_ws/unitree_sdk2/install/lib/cmake/unitree_sdk2")
```

### `libhardware_unitree_mujoco.so` 로드 시 `libddscxx.so.0 not found`

**원인:** `libunitree_sdk2.a`는 정적 링크되지만, 내부에서 참조하는 `libddscxx.so.0`는 동적 로드 필요.

**해결:** CMakeLists에 `INSTALL_RPATH` 설정으로 `.so` 자체에 경로 baked-in (6절 참고).

### `ros2_control_node`의 `free(): invalid pointer` 크래시

**원인:** CycloneDDS 0.10.2(unitree_sdk2) vs 0.10.5(/opt/ros)가 한 프로세스에 동시 로드되어 ABI 깨짐.

**해결:** DT_RPATH로 unitree_sdk2 버전 강제 우선 로드 (6절 참고).

### `spawner` 10초 × 3회 타임아웃

**원인:** OCS2의 CppAD 자동미분 공유 라이브러리 첫 컴파일이 ~40초 걸려서 `spawner`의 총 30초 대기 시간 초과.

**해결:** 첫 실행은 컴파일만 하고 종료 후, **두 번째 실행**부터는 캐시된 `.so` 파일을 즉시 로드하여 성공.

### `colcon build` 즉시 실패 — Duplicate package names

**원인:** `quadruped_temp/`가 `quadruped_ros2_control/`의 중복 클론이어서 같은 이름의 패키지가 두 곳에 존재.

**해결:** `quadruped_temp/COLCON_IGNORE` 파일 생성으로 제외.

### rosdep에서 `gz_plugin_vendor` / `gz_sim_vendor` 미해결

**원인:** `gz_quadruped_hardware/package.xml`은 Jazzy/Rolling 컨벤션의 vendor 패키지에 의존하지만 Humble 저장소엔 없음.

**해결:** `rosdep install` 시 `--skip-keys "gz_plugin_vendor gz_sim_vendor"`로 회피. CMakeLists는 `find_package(gz-sim8)`로 시스템 Gazebo를 자동 감지하므로 실제 빌드엔 vendor 패키지 불필요. (Mujoco 경로만 쓸 때는 `gz_quadruped_hardware/COLCON_IGNORE`로 아예 제외해도 무방.)

### Gazebo에서 stance 진입 시 로봇이 넘어짐 (미해결, 튜닝 필요)

**증상:** Gazebo launch 성공 → `2` 입력 → qpOASES의 `Maximum number of working set recalculations performed` 에러 반복 → 로봇이 무너짐.

**원인 복합:**
1. 컨트롤러 업데이트율 Gazebo 200Hz vs Mujoco 500Hz → WBC QP 수렴 실패 빈발
2. DART 물리 엔진의 rigid contact가 OCS2 동역학 모델과 미묘히 다름
3. Gazebo IMU 노이즈 → 칼만 필터 상태 추정 오차
4. URDF→SDF 변환 시 관절 damping/friction 매핑 손실 가능성
5. 기본 스폰 높이 0.5m가 Go2(기립 ~0.32m)엔 과도

**완화:** `height:=0.32`로 낮추고 Gazebo GUI 뜨자마자 1~2초 안에 `2` 입력. 근본 해결은 9절 TODO의 Gazebo 튜닝 항목 참고.

---

## 8. TODO

### 실제 로봇 연결 시 (아직 미진행)

- [ ] **`setup_quadruped_real.sh` 작성**: `setup_quadruped.sh`와 동일하되 실로봇용으로 변경
  - `ROS_DOMAIN_ID=0`
  - 네트워크 인터페이스 `lo` → `enp3s0`
  - `CYCLONEDDS_URI`는 여전히 unset (FastDDS 사용)
- [ ] **실로봇 네트워크 확인**: 이더넷 연결, 정적 IP `192.168.123.99/24`, `setup.sh`의 인터페이스 이름이 실제 NIC와 일치하는지 확인
- [ ] **실로봇에서 MPC 모드 진입 전 안전 체크**: Keyboard `1` (Passive)로 먼저 올리고, 로봇이 수평한 바닥에 있는지, 운동 범위에 장애물 없는지 확인
- [ ] **실로봇의 기본 sport mode service를 끌지 고려**: 내장 모션 제어가 돌면 우리 컨트롤러의 토크 명령과 충돌할 수 있음

### Gazebo Harmonic 경로 안정성 튜닝 (빌드·실행은 성공, 로봇이 넘어짐)

빌드 및 launch는 성공했으나 OCS2 MPC가 Mujoco 기준으로 튜닝되어 Gazebo에서 안정 확보 못함 (7절 참고). 개발 우선순위 낮음.

- [ ] **컨트롤러 업데이트율 500Hz 이상으로**: `gz_quadruped_hardware`가 로드하는 controller yaml의 `update_rate`를 500으로 상향
- [ ] **Gazebo world 물리 스텝 조정**: `gz_quadruped_playground/worlds/default.sdf`의 `<max_step_size>`를 0.0005 (2000Hz)로 줄여 plugin 콜백 주파수 상향
- [ ] **URDF→SDF 변환 확인**: `go2_description`의 xacro에서 `GAZEBO=true` 렌더 결과 중 joint damping, friction coefficient가 의도대로 반영되는지 점검
- [ ] **OCS2 `task.info` WBC 튜닝**: qpOASES `workingSetRecalculations` 상향 또는 MPC horizon 단축
- [ ] **Kalman filter 공분산 재튜닝**: Gazebo IMU의 노이즈 특성 대응
- [ ] (선택) `gz_quadruped_hardware/package.xml`에서 vendor 의존성 제거/Humble용으로 교체 — 현재는 `--skip-keys`로 회피 중이지만 깔끔하진 않음

### 이상적으로는 (여유 있을 때)

- [ ] `setup_local.sh`/`setup_quadruped.sh`에 workflow 전환 안전장치 (이미 워크플로우 A가 로드된 상태에서 B를 source하면 경고)
- [ ] `quadruped_temp/` 정리 — 개발에 쓰지 않으면 삭제 또는 archive
- [ ] `read_motion_state.cpp`의 `HIGH_FREQ` 플래그를 환경변수/launch-arg로 파라미터화

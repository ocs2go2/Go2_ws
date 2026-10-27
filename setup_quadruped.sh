#!/bin/bash
# Environment for quadruped_ros2_control (OCS2 / hardware_unitree_mujoco) workflow.
# Uses FastDDS for ROS2 to avoid ABI conflict with unitree_sdk2's bundled CycloneDDS 0.10.2.
# For unitree_ros2 CycloneDDS workflow (stand_go2, read_motion_state, etc.),
# use `unitree_ros2/setup_local.sh` instead — these two are mutually exclusive per terminal.

echo "Setup quadruped_ros2_control environment (FastDDS, domain 1)"
_quadruped_ws_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# 1) ROS2 base
source /opt/ros/humble/setup.bash

# 2) unitree_ros2 built packages (unitree_go/hg/api messages)
source "$_quadruped_ws_root/unitree_ros2/install/local_setup.bash"

# 3) quadruped_ros2_control + ocs2_ros2 built packages
source "$_quadruped_ws_root/install/local_setup.bash"

# 4) Keep unitree_sdk2's CycloneDDS C and C++ libraries from being mixed with
#    the ABI-incompatible copies provided by ROS Humble.
export LD_LIBRARY_PATH="$_quadruped_ws_root/unitree_sdk2/install/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
unset _quadruped_ws_root

# 5) DDS config — FastDDS for ROS2, domain 1 matching simulator
export ROS_DOMAIN_ID=1
export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
unset CYCLONEDDS_URI

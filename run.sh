#!/bin/bash

# ==========================================
# 设置: 遇到错误立即停止，使用未定义变量报错
# ==========================================
set -e
set -u

# 定义颜色
GREEN='\033[0;32m'
BLUE='\033[0;34m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

# ==========================================
# 参数处理
# ==========================================
if [ "$#" -ne 6 ]; then
    echo -e "${RED}❌ 错误: 参数数量不对！${NC}"
    echo "用法: bash run.sh <task_name> <task_config> <expert_data_num> <log_name> <train_config_name> <gpu_use>"
    exit 1
fi

task_name=${1}
task_config=${2} #对应数据路径下面
expert_data_num=${3}
log_name=${4}
train_config_name=${5}
gpu_use=${6}

model_name="${task_name}-${task_config}-${log_name}"
repo_id="${task_name}_${log_name}_repo"
source_data_dir="./processed_data/${task_name}-${task_config}-${expert_data_num}"
target_data_dir="./training_data/${model_name}"

# 状态记录文件 (以 model_name 命名，防止不同实验冲突)
STATUS_DIR="./.pipeline_status"
mkdir -p "$STATUS_DIR"
STAGE_FILE="${STATUS_DIR}/.status_${model_name}"
# 获取当前进度
CURRENT_STAGE=0
if [ -f "$STAGE_FILE" ]; then
    CURRENT_STAGE=$(cat "$STAGE_FILE")
    echo -e "${YELLOW}检测到之前的运行记录，准备从第 $((CURRENT_STAGE + 1)) 步继续...${NC}"
fi

# ==========================================
# 辅助函数：更新进度
# ==========================================
update_stage() {
    echo "$1" > "$STAGE_FILE"
}

echo -e "${BLUE}======================================================${NC}"
echo -e "${BLUE}🚀 Pipeline 启动: ${task_name} (Stage: $((CURRENT_STAGE + 1))/6)${NC}"
echo -e "${BLUE}======================================================${NC}"

# ==========================================
# 1. Process Data
# ==========================================
if [ "$CURRENT_STAGE" -lt 1 ]; then
    echo -e "${YELLOW}[1/6] 正在转换 RoboTwin 数据 -> HDF5...${NC}"
    if [ ! -f "process_data_pi0.sh" ]; then exit 1; fi
    bash process_data_pi0.sh "${task_name}" "${task_config}" "${expert_data_num}"
    update_stage 1
    echo -e "${GREEN}✅ 步骤 1 完成。${NC}"
else
    echo -e "${BLUE}⏭️ 跳过步骤 1 (已完成)${NC}"
fi

# ==========================================
# 2. Move Data
# ==========================================
if [ "$CURRENT_STAGE" -lt 2 ]; then
    echo -e "${YELLOW}[2/6] 正在移动数据...${NC}"
    mkdir -p ./training_data
    if [ -d "${target_data_dir}" ]; then
        rm -rf "${target_data_dir}"
    fi
    cp -r "${source_data_dir}/." "${target_data_dir}/"
    rm -rf "${source_data_dir}"
    update_stage 2
    echo -e "${GREEN}✅ 步骤 2 完成。${NC}"
else
    echo -e "${BLUE}⏭️ 跳过步骤 2 (已完成)${NC}"
fi

# ==========================================
# 3. Setup Cache (这类环境变量每运行必执行)
# ==========================================
echo -e "${YELLOW}[3/6] 设置 HuggingFace 缓存...${NC}"
export XDG_CACHE_HOME=/data/NAS/cache
# 步骤 3 只是变量设置，直接标为完成
update_stage 3

# ==========================================
# 4. Convert to LeRobot Format
# ==========================================
if [ "$CURRENT_STAGE" -lt 4 ]; then
    echo -e "${YELLOW}[4/6] 转换为 LeRobot 格式...${NC}"
    if [ ! -f "generate.sh" ]; then exit 1; fi
    bash generate.sh "${target_data_dir}" "${repo_id}"
    update_stage 4
    echo -e "${GREEN}✅ 步骤 4 完成。${NC}"
else
    echo -e "${BLUE}⏭️ 跳过步骤 4 (已完成)${NC}"
fi

# ==========================================
# 5. Export Config
# ==========================================
export REPO_ID="${repo_id}"
update_stage 5

# ==========================================
# 6. Finetune & Stats
# ==========================================
if [ "$CURRENT_STAGE" -lt 6 ]; then
    echo -e "${YELLOW}[6/7] 开始计算统计量 & 训练...${NC}"
    echo -e "  >>> Running compute_norm_stats.py..."
    uv run scripts/compute_norm_stats.py --config-name "${train_config_name}"
    update_stage 6
    echo -e "${GREEN}✅ 步骤 6 完成。${NC}"
else 
    echo -e "${BLUE}⏭️ 跳过步骤 6 (统计量已计算)${NC}"
fi
# 7. Train
if [ "$CURRENT_STAGE" -lt 7 ]; then
    echo -e "${YELLOW}[7/7] 开始训练 (Finetune)...${NC}"
    if [ ! -f "finetune.sh" ]; then 
        echo -e "${RED}❌ 错误: 未找到 finetune.sh${NC}"
        exit 1 
    fi
    
    bash finetune.sh "${train_config_name}" "${model_name}" "${gpu_use}"
    
    # 全部结束后，清理状态文件
    rm "$STAGE_FILE"
    echo -e "${GREEN}✅ 所有流程圆满完成！${NC}"
else
    echo -e "${BLUE}⏭️ 跳过步骤 7 (已完成)${NC}"
fi
echo -e "${BLUE}🚀 测试使用repo_id: export REPO_ID="${repo_id}"" 
echo -e "${BLUE}======================================================${NC}"


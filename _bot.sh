#!/bin/bash

# 动态获取当前脚本所在的绝对路径
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# ==========================================
# 1. 加载 .env 配置文件
# ==========================================
ENV_FILE="${SCRIPT_DIR}/.env"

if [ -f "$ENV_FILE" ]; then
    # 开启自动导出环境变量
    set -a
    source "$ENV_FILE"
    set +a
else
    echo "❌ 错误：找不到配置文件 $ENV_FILE"
    exit 1
fi

# 校验配置是否成功加载
if [ -z "$TG_BOT_TOKEN" ] || [ -z "$TG_CHAT_ID" ]; then
    echo "❌ 错误：.env 文件中未配置 TG_BOT_TOKEN 或 TG_CHAT_ID。"
    exit 1
fi

# 将记录文件保存在脚本同级目录下
LAST_TIME_FILE="${SCRIPT_DIR}/last_weather_time.txt"


echo "正在抓取最新上海市气象报告..."

# ==========================================
# 2. 请求底层 API
# ==========================================
RAW_JSON=$(curl -s --compressed 'http://smb.shweather.cn:5678/smb/Home/TxtAction' \
  -H 'User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:148.0) Gecko/20100101 Firefox/148.0' \
  -H 'Accept: application/json, text/javascript, */*; q=0.01' \
  -H 'Accept-Language: zh-CN,zh;q=0.9,zh-TW;q=0.8,zh-HK;q=0.7,en-US;q=0.6,en;q=0.5' \
  -H 'Accept-Encoding: gzip, deflate' \
  -H 'Origin: http://sh.cma.gov.cn' \
  -H 'Connection: keep-alive' \
  -H 'Referer: http://sh.cma.gov.cn/')

if [ -z "$RAW_JSON" ]; then
    echo "❌ 错误：接口无响应。"
    exit 1
fi

# ==========================================
# 3. 数据解析与去重逻辑 (增强兼容版)
# ==========================================
FULL_REPORT=$(echo "$RAW_JSON" | jq -r '.infodetail' | tr -d '\r')

# 提取当前报告的时间
CURRENT_TIME=$(echo "$FULL_REPORT" | grep -oE '[0-9]{4}年[0-9]{1,2}月[0-9]{1,2}日[0-9]{1,2}点钟')

# --- 核心去重判断 ---
if [ -f "$LAST_TIME_FILE" ]; then
    LAST_TIME=$(cat "$LAST_TIME_FILE")
    if [ "$CURRENT_TIME" == "$LAST_TIME" ]; then
        echo "⏳ 报告时间 ($CURRENT_TIME) 与上次推送一致，跳过推送。"
        exit 0
    fi
fi
# --------------------

# 提取正文：使用 .* 正则兼容“今天和明天”以及“今天夜里和明天”
CONTENT=$(echo "$FULL_REPORT" | awk '/今天.*明天上海市天气预报：/{flag=1; next} flag && NF {sub(/^[ \t\xA0]+/, ""); print; flag=0}')

# 拼接美化后的富文本 (小标题改为通用的“最新天气预报”)
REPORT="🌤 <b>上海市气象报告</b>
📅 <i>${CURRENT_TIME}</i>

📍 <b>最新天气预报：</b>
${CONTENT}"

# ==========================================
# 4. 推送并更新状态
# ==========================================
if [ -n "$CONTENT" ] && [ -n "$CURRENT_TIME" ]; then
    echo "🆕 检测到新预报 ($CURRENT_TIME)，准备推送..."

    TG_RESPONSE=$(curl -s -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" \
        -d "chat_id=${TG_CHAT_ID}" \
        --data-urlencode "parse_mode=HTML" \
        --data-urlencode "text=${REPORT}")

    TG_STATUS=$(echo "$TG_RESPONSE" | jq -r '.ok')

    if [ "$TG_STATUS" = "true" ]; then
        echo "🚀 Telegram 推送成功！"
        # 推送成功后，将当前时间写入文件，供下次对比
        echo "$CURRENT_TIME" > "$LAST_TIME_FILE"
    else
        echo "❌ Telegram 推送失败："
        echo "$TG_RESPONSE" | jq .
    fi
else
    echo "❌ 提取失败，请检查网页结构。"
fi

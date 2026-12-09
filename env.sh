# OrigoX 原生鸿蒙构建环境；可用 DEVECO_HOME 指定其他安装位置。
# 用法: source env.sh
DEVECO_APP="${DEVECO_HOME:-/Applications/DevEco-Studio.app}"
DEVECO_APP="${DEVECO_APP%/Contents}"
if [ ! -d "$DEVECO_APP/Contents/sdk" ]; then
  DEVECO_APP="/Applications/DevEco-Studio.app"
fi
export DEVECO_SDK_HOME="$DEVECO_APP/Contents/sdk"
export JAVA_HOME="$DEVECO_APP/Contents/jbr/Contents/Home"
DEVECO_TOOLS="$DEVECO_APP/Contents/tools"
export PATH="$DEVECO_TOOLS/hvigor/bin:$DEVECO_TOOLS/ohpm/bin:$DEVECO_TOOLS/node/bin:$PATH"
# hvigor 构建用（unsigned 产物在 entry/build/default/outputs/default/）
alias hvigor-build='hvigorw assembleHap --no-daemon'
export PATH="$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"

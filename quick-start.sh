#!/bin/bash

# Joplin Server 快速部署脚本
# 适用于 macOS 和 Linux 系统

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 打印带颜色的消息
print_message() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 检查是否安装了 Docker
check_docker() {
    if ! command -v docker &> /dev/null; then
        print_error "Docker 未安装。请先安装 Docker Desktop："
        print_message "macOS: https://docs.docker.com/docker-for-mac/install/"
        print_message "或使用 Homebrew: brew install --cask docker"
        exit 1
    fi
    print_message "Docker 已安装: $(docker --version)"
}

# 检查是否安装了 Docker Compose
check_docker_compose() {
    if ! command -v docker-compose &> /dev/null; then
        print_error "Docker Compose 未安装"
        exit 1
    fi
    print_message "Docker Compose 已安装: $(docker-compose --version)"
}

# 创建环境配置文件
setup_environment() {
    print_message "设置环境配置..."

    if [ ! -f .env ]; then
        cp .env-sample .env
        print_message "已创建 .env 配置文件"

        # 生成随机密码
        DB_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
        API_KEY=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)

        # 更新 .env 文件
        sed -i '' "s/# APP_BASE_URL=https:\/\/example.com\/joplin/APP_BASE_URL=http:\/\/localhost:22300/" .env
        sed -i '' "s/# APP_PORT=22300/APP_PORT=22300/" .env
        sed -i '' "s/# DB_CLIENT=pg/DB_CLIENT=pg/" .env
        sed -i '' "s/# POSTGRES_PASSWORD=joplin/POSTGRES_PASSWORD=${DB_PASSWORD}/" .env
        sed -i '' "s/# POSTGRES_DATABASE=joplin/POSTGRES_DATABASE=joplin/" .env
        sed -i '' "s/# POSTGRES_USER=joplin/POSTGRES_USER=joplin/" .env
        sed -i '' "s/# POSTGRES_PORT=5432/POSTGRES_PORT=5432/" .env
        sed -i '' "s/# POSTGRES_HOST=localhost/POSTGRES_HOST=db/" .env
        sed -i '' "s/# TRANSCRIBE_API_KEY=secret_string_shared_between_server_and_transcribe/TRANSCRIBE_API_KEY=${API_KEY}/" .env

        print_warning "已使用随机密码更新 .env 文件"
        print_message "数据库密码: ${DB_PASSWORD}"
        print_message "API 密钥: ${API_KEY}"
    else
        print_warning ".env 文件已存在，跳过配置"
    fi
}

# 启动服务
start_services() {
    print_message "启动 Joplin Server..."

    # 检查是否有旧容器在运行
    if docker-compose ps | grep -q "Up"; then
        print_warning "检测到正在运行的服务，先停止..."
        docker-compose down
    fi

    # 启动服务
    docker-compose --profile server up -d

    print_message "等待服务启动..."
    sleep 10

    # 检查服务状态
    if docker-compose ps | grep -q "Up"; then
        print_message "服务启动成功！"
        docker-compose ps
    else
        print_error "服务启动失败"
        docker-compose logs app
        exit 1
    fi
}

# 等待数据库就绪
wait_for_database() {
    print_message "等待数据库就绪..."

    for i in {1..30}; do
        if docker-compose exec -T db pg_isready -U joplin > /dev/null 2>&1; then
            print_message "数据库已就绪"
            return 0
        fi
        echo -n "."
        sleep 2
    done

    print_error "数据库启动超时"
    exit 1
}

# 创建管理员账户
create_admin() {
    print_message "创建管理员账户..."

    # 检查是否已存在管理员账户
    if docker-compose exec -T app node tools/list-admins.js 2>/dev/null | grep -q "Admins:"; then
        print_warning "已存在管理员账户，跳过创建"
        return 0
    fi

    # 提示输入管理员信息
    echo
    read -p "请输入管理员用户名: " USERNAME
    read -p "请输入管理员邮箱: " EMAIL
    read -s -p "请输入管理员密码: " PASSWORD
    echo
    read -s -p "请再次输入密码确认: " PASSWORD_CONFIRM
    echo

    if [ "$PASSWORD" != "$PASSWORD_CONFIRM" ]; then
        print_error "密码不匹配"
        exit 1
    fi

    # 创建管理员账户
    if docker-compose exec -T app node tools/create-admin-account.js "$USERNAME" "$EMAIL" "$PASSWORD"; then
        print_message "管理员账户创建成功！"
    else
        print_error "管理员账户创建失败"
        exit 1
    fi
}

# 验证部署
verify_deployment() {
    print_message "验证部署..."

    # 等待服务完全启动
    sleep 5

    # 测试 API 端点
    if curl -s http://localhost:22300/api/ping > /dev/null; then
        print_message "✓ API 响应正常"
    else
        print_error "✗ API 无响应"
        return 1
    fi

    # 显示访问信息
    echo
    print_message "🎉 Joplin Server 部署成功！"
    echo
    print_message "访问信息："
    print_message "• 服务器地址: http://localhost:22300"
    print_message "• API 端点: http://localhost:22300/api"
    print_message "• 数据库端口: 5432"
    echo
    print_message "客户端配置："
    print_message "• 同步类型: Joplin Server"
    print_message "• 服务器 URL: http://localhost:22300"
    print_message "• 邮箱: 您设置的管理员邮箱"
    print_message "• 密码: 您设置的管理员密码"
    echo
    print_message "常用命令："
    print_message "• 查看日志: docker-compose logs -f app"
    print_message "• 停止服务: docker-compose down"
    print_message "• 重启服务: docker-compose restart"
    print_message "• 进入容器: docker-compose exec app bash"
    echo
}

# 主函数
main() {
    echo "🚀 Joplin Server 快速部署脚本"
    echo "================================"
    echo

    check_docker
    check_docker_compose
    setup_environment
    start_services
    wait_for_database
    create_admin
    verify_deployment
}

# 运行主函数
main
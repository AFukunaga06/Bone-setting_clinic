#!/bin/bash
# FAQボット簡単起動スクリプト

echo "🤖 ABC整体院 FAQボット管理システム"
echo "=================================="

# 使用法表示
show_usage() {
    echo ""
    echo "📋 利用可能なコマンド:"
    echo "  ./start_faq.sh init         # 初期セットアップ（プロフィール→FAQ生成）"
    echo "  ./start_faq.sh web          # Webサーバー起動（ブラウザでアクセス）"
    echo "  ./start_faq.sh bot          # FAQボット起動（コマンドライン版）"
    echo "  ./start_faq.sh ask \"質問\"   # 単発質問"
    echo "  ./start_faq.sh collect \"?\" # 不明質問を記録"
    echo "  ./start_faq.sh review       # 週次レビュー（FAQ追加）"
    echo "  ./start_faq.sh stats        # 統計情報表示"
    echo "  ./start_faq.sh list         # 全FAQ一覧"
    echo ""
    echo "🌐 Web版: http://localhost:5000"
    echo ""
}

case "$1" in
    "init")
        echo "🚀 初期セットアップを実行..."
        python3 generate_faq.py
        echo "✅ 基本FAQ生成完了"
        echo ""
        echo "🌐 次は Web版を起動してみてください:"
        echo "   ./start_faq.sh web"
        ;;
    
    "web")
        echo "🌐 Webサーバー起動中..."
        echo "   ブラウザで http://localhost:5000 にアクセスしてください"
        echo "   停止するには Ctrl+C を押してください"
        echo ""
        # 必要なパッケージをインストール
        pip3 install flask pyyaml --quiet
        python3 web_faq.py
        ;;
    
    "bot")
        echo "🤖 FAQボット起動中..."
        python3 faq_bot.py
        ;;
    
    "ask")
        if [ -z "$2" ]; then
            echo "❌ 質問内容を指定してください"
            echo "例: ./start_faq.sh ask \"営業時間は？\""
        else
            python3 faq_bot.py ask "$2"
        fi
        ;;
    
    "collect")
        if [ -z "$2" ]; then
            echo "❌ 記録する質問を指定してください"
            echo "例: ./start_faq.sh collect \"保険は使えますか？\""
        else
            python3 collect_questions.py "$2"
        fi
        ;;
    
    "review")
        echo "📊 週次レビューを開始..."
        python3 weekly_review.py review
        ;;
    
    "stats")
        python3 faq_bot.py stats
        ;;
    
    "list")
        python3 weekly_review.py list
        ;;
    
    *)
        show_usage
        ;;
esac
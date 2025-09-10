#!/usr/bin/env python3
"""
Web版FAQボット - Flask使用
"""
from flask import Flask, render_template, request, jsonify
import json
import os
from faq_bot import FAQBot

app = Flask(__name__)
bot = FAQBot()

@app.route('/')
def index():
    """メインページ"""
    return render_template('index.html')

@app.route('/api/ask', methods=['POST'])
def ask_question():
    """質問APIエンドポイント"""
    data = request.get_json()
    question = data.get('question', '').strip()
    
    if not question:
        return jsonify({
            'error': '質問を入力してください'
        }), 400
    
    result = bot.answer_question(question)
    
    return jsonify({
        'question': question,
        'answer': result['answer'],
        'confidence': result['confidence'],
        'collected': result.get('collected', False),
        'uncertain': result.get('uncertain', False)
    })

@app.route('/api/stats')
def get_stats():
    """統計情報API"""
    return jsonify({
        'total_faqs': len(bot.faqs),
        'questions_collected': len(bot.collector.load_questions())
    })

if __name__ == '__main__':
    # テンプレートディレクトリ作成
    os.makedirs('templates', exist_ok=True)
    os.makedirs('static', exist_ok=True)
    
    app.run(host='0.0.0.0', port=5000, debug=True)
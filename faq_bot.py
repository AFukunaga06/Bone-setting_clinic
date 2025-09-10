#!/usr/bin/env python3
"""
FAQボット本体 - コールドスタート方式
元データがない状態でも動作し、学習しながら改善していく
"""
import json
import os
import re
from datetime import datetime
from difflib import SequenceMatcher
from collect_questions import QuestionCollector

class FAQBot:
    def __init__(self):
        self.basic_faq_path = "data/basic_faq.json"
        self.custom_faq_path = "data/custom_faq.json"
        self.collector = QuestionCollector()
        self.faqs = self.load_all_faqs()
    
    def load_all_faqs(self):
        """全FAQを読み込み統合"""
        all_faqs = []
        
        # 基本FAQ読み込み
        if os.path.exists(self.basic_faq_path):
            with open(self.basic_faq_path, 'r', encoding='utf-8') as f:
                basic_data = json.load(f)
                for faq in basic_data.get('faqs', []):
                    faq['source'] = 'basic'
                    all_faqs.append(faq)
        
        # カスタムFAQ読み込み
        if os.path.exists(self.custom_faq_path):
            with open(self.custom_faq_path, 'r', encoding='utf-8') as f:
                custom_data = json.load(f)
                for faq in custom_data.get('faqs', []):
                    faq['source'] = 'custom'
                    all_faqs.append(faq)
        
        return all_faqs
    
    def similarity(self, a, b):
        """2つの文字列の類似度を計算（0-1）"""
        return SequenceMatcher(None, a.lower(), b.lower()).ratio()
    
    def find_best_match(self, question, threshold=0.6):
        """質問に最も近いFAQを検索"""
        if not self.faqs:
            return None, 0
        
        best_match = None
        best_score = 0
        
        for faq in self.faqs:
            # 質問文との類似度
            question_score = self.similarity(question, faq['question'])
            
            # タグとの類似度（ボーナス）
            tag_score = 0
            if 'tags' in faq:
                for tag in faq['tags']:
                    if tag in question:
                        tag_score += 0.2
            
            total_score = question_score + min(tag_score, 0.3)
            
            if total_score > best_score:
                best_score = total_score
                best_match = faq
        
        return best_match, best_score
    
    def answer_question(self, question):
        """質問に回答"""
        question = question.strip()
        if not question:
            return "質問を入力してください。"
        
        # 既存FAQから検索
        match, score = self.find_best_match(question)
        
        if match and score >= 0.6:
            # 高い類似度で一致
            return {
                "answer": match['answer'],
                "confidence": score,
                "source": match.get('source', 'unknown'),
                "matched_question": match['question']
            }
        elif match and score >= 0.4:
            # 中程度の類似度 - 確認を促す
            return {
                "answer": f"もしかして「{match['question']}」についてでしょうか？\n\n{match['answer']}",
                "confidence": score,
                "source": match.get('source', 'unknown'),
                "matched_question": match['question'],
                "uncertain": True
            }
        else:
            # 一致なし - 質問を収集
            self.collector.collect_question(question, {
                "best_match": match['question'] if match else None,
                "best_score": score
            })
            
            return {
                "answer": "申し訳ございませんが、その質問にはお答えできません。\n詳しくはお電話でお問い合わせください: 045-000-0000",
                "confidence": 0,
                "collected": True,
                "message": "ご質問を記録させていただきました。今後のFAQ改善に活用します。"
            }
    
    def interactive_mode(self):
        """インタラクティブモード"""
        print("🤖 ABC整体院FAQボットです")
        print("ご質問をどうぞ（'quit'で終了）")
        print("=" * 50)
        
        while True:
            try:
                question = input("\n❓ ご質問: ").strip()
                
                if question.lower() in ['quit', 'exit', '終了']:
                    print("ありがとうございました！")
                    break
                
                if not question:
                    continue
                
                # 回答生成
                result = self.answer_question(question)
                
                # 回答表示
                print(f"\n🏪 ABC整体院:")
                print(result['answer'])
                
                # デバッグ情報（必要に応じて）
                if result['confidence'] > 0:
                    print(f"   (類似度: {result['confidence']:.2f})")
                
                if result.get('collected'):
                    print(f"   💡 {result['message']}")
                    
            except KeyboardInterrupt:
                print("\n\nありがとうございました！")
                break
            except Exception as e:
                print(f"エラーが発生しました: {e}")
    
    def batch_test(self, test_questions):
        """バッチテスト"""
        print("🧪 バッチテスト実行")
        print("=" * 50)
        
        for i, question in enumerate(test_questions, 1):
            print(f"\n{i}. 質問: {question}")
            result = self.answer_question(question)
            print(f"   回答: {result['answer'][:100]}...")
            print(f"   信頼度: {result['confidence']:.2f}")

def main():
    """メイン関数"""
    import sys
    
    bot = FAQBot()
    
    if len(sys.argv) > 1:
        command = sys.argv[1]
        
        if command == "test":
            # テスト質問
            test_questions = [
                "営業時間は？",
                "いくらですか？",
                "予約したいです",
                "マッサージは何分ですか？",  # 不明質問
                "保険使えますか？"  # 不明質問
            ]
            bot.batch_test(test_questions)
            
        elif command == "ask":
            if len(sys.argv) > 2:
                question = " ".join(sys.argv[2:])
                result = bot.answer_question(question)
                print(result['answer'])
            else:
                print("使用法: python3 faq_bot.py ask \"質問内容\"")
        
        elif command == "stats":
            print(f"📚 読み込み済みFAQ: {len(bot.faqs)}件")
            bot.collector.show_stats()
            
        else:
            print("使用法:")
            print("  python3 faq_bot.py              # インタラクティブモード")
            print("  python3 faq_bot.py test         # バッチテスト")
            print("  python3 faq_bot.py ask \"質問\"   # 単発質問")
            print("  python3 faq_bot.py stats        # 統計表示")
    else:
        bot.interactive_mode()

if __name__ == "__main__":
    main()
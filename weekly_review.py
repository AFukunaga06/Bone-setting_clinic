#!/usr/bin/env python3
"""
FAQボット: 週次レビューシステム
1週間分の不明質問をレビューして、FAQ追加を支援
"""
import json
import os
from datetime import datetime, timedelta
from collect_questions import QuestionCollector

class WeeklyReviewer:
    def __init__(self):
        self.collector = QuestionCollector()
        self.faq_path = "data/basic_faq.json"
        self.custom_faq_path = "data/custom_faq.json"
    
    def show_weekly_report(self, days=7):
        """週次レポート表示"""
        recent_questions = self.collector.get_recent_questions(days)
        
        print(f"\n📅 過去{days}日間のレビューレポート")
        print("=" * 50)
        
        if not recent_questions:
            print("📭 新しい質問はありませんでした")
            return
        
        print(f"🔍 収集された質問: {len(recent_questions)}件\n")
        
        # 質問を日付順で表示
        for i, q in enumerate(recent_questions, 1):
            timestamp = datetime.fromisoformat(q['timestamp'])
            print(f"{i:2d}. [{timestamp.strftime('%m/%d %H:%M')}] {q['question']}")
            if q['status'] != 'new':
                print(f"     ステータス: {q['status']}")
        
        print(f"\n💡 FAQ追加候補の選択:")
        print("   よくある質問として追加したい項目の番号を入力してください")
        print("   複数選択可（例: 1,3,5 または 1-3）")
        print("   スキップする場合は Enter")
        
        return recent_questions
    
    def add_custom_faq(self, question, answer, tags=None):
        """カスタムFAQを追加"""
        if not os.path.exists(self.custom_faq_path):
            custom_data = {
                "created_at": datetime.now().isoformat(),
                "faqs": []
            }
        else:
            with open(self.custom_faq_path, 'r', encoding='utf-8') as f:
                custom_data = json.load(f)
        
        new_faq = {
            "question": question,
            "answer": answer,
            "tags": tags or [],
            "added_at": datetime.now().isoformat(),
            "source": "weekly_review"
        }
        
        custom_data["faqs"].append(new_faq)
        custom_data["updated_at"] = datetime.now().isoformat()
        
        with open(self.custom_faq_path, 'w', encoding='utf-8') as f:
            json.dump(custom_data, f, ensure_ascii=False, indent=2)
        
        print(f"✅ カスタムFAQに追加しました: {question}")
    
    def interactive_review(self, days=7):
        """インタラクティブなレビューセッション"""
        recent_questions = self.show_weekly_report(days)
        
        if not recent_questions:
            return
        
        try:
            selection = input("\n番号を選択してください: ").strip()
            if not selection:
                print("スキップしました")
                return
            
            # 番号解析
            selected_indices = self.parse_selection(selection, len(recent_questions))
            
            for idx in selected_indices:
                question_data = recent_questions[idx - 1]
                question = question_data['question']
                
                print(f"\n📝 FAQ追加: {question}")
                answer = input("回答を入力してください: ").strip()
                
                if answer:
                    tags_input = input("タグ（カンマ区切り、省略可）: ").strip()
                    tags = [tag.strip() for tag in tags_input.split(',')] if tags_input else []
                    
                    self.add_custom_faq(question, answer, tags)
                else:
                    print("スキップしました")
        
        except KeyboardInterrupt:
            print("\n中断されました")
        except Exception as e:
            print(f"エラー: {e}")
    
    def parse_selection(self, selection, max_num):
        """選択文字列を解析（例: "1,3,5" or "1-3"）"""
        indices = []
        
        for part in selection.split(','):
            part = part.strip()
            if '-' in part:
                start, end = map(int, part.split('-'))
                indices.extend(range(start, end + 1))
            else:
                indices.append(int(part))
        
        # 範囲チェック
        valid_indices = [i for i in indices if 1 <= i <= max_num]
        return sorted(set(valid_indices))
    
    def show_all_faqs(self):
        """全FAQを表示"""
        print("\n📚 現在のFAQ一覧")
        print("=" * 50)
        
        # 基本FAQ
        if os.path.exists(self.faq_path):
            with open(self.faq_path, 'r', encoding='utf-8') as f:
                basic_faqs = json.load(f)['faqs']
            print(f"🏪 基本FAQ: {len(basic_faqs)}件")
            for i, faq in enumerate(basic_faqs, 1):
                print(f"  {i:2d}. {faq['question']}")
        
        # カスタムFAQ
        if os.path.exists(self.custom_faq_path):
            with open(self.custom_faq_path, 'r', encoding='utf-8') as f:
                custom_faqs = json.load(f)['faqs']
            print(f"\n➕ 追加FAQ: {len(custom_faqs)}件")
            for i, faq in enumerate(custom_faqs, 1):
                print(f"  {i:2d}. {faq['question']}")

def main():
    """メインコマンド"""
    import sys
    
    reviewer = WeeklyReviewer()
    
    if len(sys.argv) > 1:
        command = sys.argv[1]
        if command == "report":
            days = int(sys.argv[2]) if len(sys.argv) > 2 else 7
            reviewer.show_weekly_report(days)
        elif command == "list":
            reviewer.show_all_faqs()
        elif command == "review":
            days = int(sys.argv[2]) if len(sys.argv) > 2 else 7
            reviewer.interactive_review(days)
        else:
            print("使用法:")
            print("  python3 weekly_review.py report [日数]  # レポート表示")
            print("  python3 weekly_review.py review [日数]  # インタラクティブレビュー") 
            print("  python3 weekly_review.py list          # FAQ一覧表示")
    else:
        reviewer.interactive_review()

if __name__ == "__main__":
    main()
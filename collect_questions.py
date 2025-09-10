#!/usr/bin/env python3
"""
FAQボット: 不明質問収集システム
答えられない質問を収集して蓄積する
"""
import json
import os
from datetime import datetime

class QuestionCollector:
    def __init__(self, storage_path="data/unknown_questions.jsonl"):
        self.storage_path = storage_path
        self.ensure_storage_dir()
    
    def ensure_storage_dir(self):
        """保存ディレクトリの確保"""
        os.makedirs(os.path.dirname(self.storage_path), exist_ok=True)
    
    def collect_question(self, question, context=None):
        """不明質問を記録"""
        entry = {
            "timestamp": datetime.now().isoformat(),
            "question": question.strip(),
            "context": context or {},
            "status": "new",
            "answer_added": False
        }
        
        # JSONL形式で追記保存
        with open(self.storage_path, 'a', encoding='utf-8') as f:
            f.write(json.dumps(entry, ensure_ascii=False) + '\n')
        
        print(f"📝 不明質問を記録しました: {question[:30]}...")
        return entry
    
    def load_questions(self):
        """収集した質問を読み込み"""
        if not os.path.exists(self.storage_path):
            return []
        
        questions = []
        with open(self.storage_path, 'r', encoding='utf-8') as f:
            for line in f:
                if line.strip():
                    questions.append(json.loads(line.strip()))
        return questions
    
    def get_recent_questions(self, days=7):
        """最近N日間の質問を取得"""
        from datetime import timedelta
        
        all_questions = self.load_questions()
        cutoff = datetime.now() - timedelta(days=days)
        
        recent = []
        for q in all_questions:
            q_time = datetime.fromisoformat(q['timestamp'])
            if q_time >= cutoff:
                recent.append(q)
        
        return recent
    
    def show_stats(self):
        """収集統計を表示"""
        questions = self.load_questions()
        recent = self.get_recent_questions(7)
        
        print(f"\n📊 質問収集統計:")
        print(f"　総質問数: {len(questions)}件")
        print(f"　最近7日間: {len(recent)}件")
        
        # 未対応の質問
        new_questions = [q for q in questions if q['status'] == 'new']
        print(f"　未対応: {len(new_questions)}件")
        
        return {
            "total": len(questions),
            "recent": len(recent),
            "new": len(new_questions)
        }

def collect_command():
    """コマンドラインから質問収集"""
    import sys
    
    if len(sys.argv) < 2:
        print("使用法: python3 collect_questions.py \"質問内容\"")
        print("例: python3 collect_questions.py \"マッサージは何分ですか？\"")
        return
    
    question = " ".join(sys.argv[1:])
    collector = QuestionCollector()
    collector.collect_question(question)
    collector.show_stats()

if __name__ == "__main__":
    collect_command()
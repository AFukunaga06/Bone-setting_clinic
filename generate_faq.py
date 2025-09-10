#!/usr/bin/env python3
"""
FAQボット: プロフィールから基本FAQ自動生成
"""
import yaml
import json
from datetime import datetime

def load_profile(profile_path="data/profile.yml"):
    """店舗プロフィールを読み込み"""
    with open(profile_path, 'r', encoding='utf-8') as f:
        return yaml.safe_load(f)

def generate_basic_faq(profile):
    """プロフィール情報から基本FAQを自動生成"""
    store = profile['store']
    
    faqs = [
        {
            "question": "営業時間を教えてください",
            "answer": f"営業時間は{store['hours']}です。",
            "tags": ["営業時間", "時間"]
        },
        {
            "question": "場所はどこですか？",
            "answer": f"住所は{store['address']}です。",
            "tags": ["住所", "場所", "アクセス"]
        },
        {
            "question": "電話番号を教えてください",
            "answer": f"お電話は{store['phone']}です。",
            "tags": ["電話", "連絡先"]
        },
        {
            "question": "料金はいくらですか？",
            "answer": f"料金は{store['price']}となっております。",
            "tags": ["料金", "価格", "値段"]
        },
        {
            "question": "予約方法を教えてください",
            "answer": f"予約方法：{store['reservation']}",
            "tags": ["予約", "予約方法"]
        },
        {
            "question": "キャンセルポリシーは？",
            "answer": f"キャンセルについて：{store['cancel_policy']}",
            "tags": ["キャンセル", "変更"]
        },
        {
            "question": "支払い方法は何が使えますか？",
            "answer": f"お支払い方法：{store['payment']}がご利用いただけます。",
            "tags": ["支払い", "決済", "カード"]
        },
        {
            "question": "駐車場はありますか？",
            "answer": f"駐車場について：{store['parking']}",
            "tags": ["駐車場", "車", "パーキング"]
        }
    ]
    
    # 保険適応情報があれば追加
    if store.get('insurance'):
        faqs.append({
            "question": "保険は使えますか？",
            "answer": f"保険について：{store['insurance']}です。",
            "tags": ["保険", "保険適応", "健康保険"]
        })
    
    # notesがあれば追加情報として
    if store.get('notes'):
        faqs.append({
            "question": "その他の情報はありますか？",
            "answer": f"その他：{store['notes']}",
            "tags": ["その他", "追加情報"]
        })
    
    return {
        "generated_at": datetime.now().isoformat(),
        "store_name": store['name'],
        "faqs": faqs
    }

def save_faq(faq_data, output_path="data/basic_faq.json"):
    """生成したFAQをJSONで保存"""
    with open(output_path, 'w', encoding='utf-8') as f:
        json.dump(faq_data, f, ensure_ascii=False, indent=2)

if __name__ == "__main__":
    print("📋 基本FAQ自動生成を開始...")
    
    # プロフィール読み込み
    profile = load_profile()
    print(f"✅ プロフィール読み込み完了: {profile['store']['name']}")
    
    # FAQ生成
    faq_data = generate_basic_faq(profile)
    print(f"✅ {len(faq_data['faqs'])}件のFAQを生成しました")
    
    # 保存
    save_faq(faq_data)
    print("✅ data/basic_faq.json に保存完了")
    
    # プレビュー
    print("\n🔍 生成されたFAQプレビュー:")
    for i, faq in enumerate(faq_data['faqs'][:3], 1):
        print(f"{i}. Q: {faq['question']}")
        print(f"   A: {faq['answer']}")
        print()
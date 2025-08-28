#!/usr/bin/env python3
# -*- coding: utf-8 -*-

import requests
from bs4 import BeautifulSoup
import re
import gspread
from google.oauth2.service_account import Credentials
import json
import time
from typing import Dict, Optional, List

class ProductDataExtractor:
    def __init__(self):
        self.session = requests.Session()
        self.session.headers.update({
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
        })
    
    def extract_product_data(self, url: str) -> Optional[Dict[str, str]]:
        """指定されたURLから商品データを抽出"""
        try:
            print(f"処理中: {url}")
            response = self.session.get(url)
            response.raise_for_status()
            soup = BeautifulSoup(response.content, 'html.parser')
            
            # 商品データを格納する辞書
            product_data = {}
            
            # JANコードを抽出
            jan_code = self._find_data_by_pattern(soup, r'JAN|ＪＡＮ', r'\d{13}')
            if jan_code:
                product_data['JANコード'] = jan_code
            
            # ブランド名を抽出
            brand_name = self._find_data_by_pattern(soup, r'ブランド|メーカー', r'[^\d\s\-]+')
            if brand_name:
                product_data['ブランド名'] = brand_name
            
            # 商品名を抽出（通常はh1タグまたはタイトル）
            title_element = soup.find('h1') or soup.find('title')
            if title_element:
                product_data['商品名'] = title_element.get_text(strip=True)
            
            # 規格を抽出
            spec_code = self._find_data_by_pattern(soup, r'規格|型番|品番', r'[A-Z0-9\-]+')
            if spec_code:
                product_data['規格'] = spec_code
            
            # サイズを抽出
            size_text = self._find_data_by_pattern(soup, r'サイズ|寸法', r'幅.*?mm')
            if size_text:
                product_data['商品サイズ'] = size_text
            
            # 重量を抽出
            weight_text = self._find_data_by_pattern(soup, r'重量|重さ', r'\d+[gｇ]')
            if weight_text:
                product_data['重量'] = weight_text
            
            return product_data
            
        except Exception as e:
            print(f"データ抽出エラー ({url}): {e}")
            return None
    
    def _find_data_by_pattern(self, soup, label_pattern: str, data_pattern: str) -> Optional[str]:
        """ラベルパターンから関連するデータパターンを検索"""
        try:
            # 全てのテキストノードから検索
            all_text = soup.get_text()
            
            # ラベルの後にデータがある場合
            label_match = re.search(label_pattern, all_text)
            if label_match:
                # ラベル位置から後方検索
                text_after_label = all_text[label_match.end():]
                data_match = re.search(data_pattern, text_after_label)
                if data_match:
                    return data_match.group(0)
            
            # 全体からデータパターンを直接検索
            data_match = re.search(data_pattern, all_text)
            if data_match:
                return data_match.group(0)
            
            return None
        except:
            return None

class GoogleSheetsProcessor:
    def __init__(self, credentials_file: str = None):
        """Google Sheets APIの初期化"""
        self.scope = [
            'https://www.googleapis.com/auth/spreadsheets',
            'https://www.googleapis.com/auth/drive'
        ]
        
        # 認証情報の設定（サービスアカウントキーまたはOAuth）
        if credentials_file:
            self.credentials = Credentials.from_service_account_file(
                credentials_file, scopes=self.scope)
        else:
            # 環境変数やその他の認証方法を使用する場合
            self.credentials = None
        
        # スプレッドシートID
        self.spreadsheet_id = "1u86Whpi2aA9PUXWA-Z1-hi_W8Knq9hKBj2YfPUn7ays"
        
        if self.credentials:
            self.gc = gspread.authorize(self.credentials)
            self.spreadsheet = self.gc.open_by_key(self.spreadsheet_id)
        else:
            print("認証情報が設定されていません。認証なしモードで実行します。")
            self.gc = None
            self.spreadsheet = None
    
    def get_urls_from_column_b(self, worksheet_name: str = "シート1") -> List[str]:
        """B2から順番にURLを取得（空白セルまで）"""
        try:
            if not self.spreadsheet:
                print("スプレッドシートにアクセスできません。")
                return []
            
            worksheet = self.spreadsheet.worksheet(worksheet_name)
            
            # B2から順番に空白セルまで取得
            urls = []
            row = 2  # B2から開始
            
            while True:
                try:
                    # 1セルずつ取得
                    cell_value = worksheet.cell(row, 2).value  # B列は2番目
                    
                    # セルが空または空白文字列の場合は終了
                    if not cell_value or not cell_value.strip():
                        print(f"B{row}セルが空白のため処理を終了します")
                        break
                    
                    # URLを追加
                    urls.append((row, cell_value.strip()))
                    print(f"B{row}: {cell_value.strip()}")
                    row += 1
                    
                except Exception as cell_error:
                    print(f"B{row}セルの読み取りエラー: {cell_error}")
                    break
            
            return urls
            
        except Exception as e:
            print(f"URL取得エラー: {e}")
            return []
    
    def write_product_data(self, worksheet_name: str, row: int, data: Dict[str, str]):
        """商品データをスプレッドシートに書き込み"""
        try:
            if not self.spreadsheet:
                print("スプレッドシートにアクセスできません。")
                return False
            
            worksheet = self.spreadsheet.worksheet(worksheet_name)
            
            # ヘッダーの設定（1行目のみ）
            if row == 2:  # 最初のデータ行の場合
                headers = ["URL", "JANコード", "ブランド名", "商品名", "規格", "商品サイズ", "重量"]
                worksheet.update("A1:G1", [headers])
            
            # データの書き込み（C列から開始）
            values = [
                data.get('JANコード', ''),
                data.get('ブランド名', ''),
                data.get('商品名', ''),
                data.get('規格', ''),
                data.get('商品サイズ', ''),
                data.get('重量', '')
            ]
            
            # C列からH列に書き込み
            range_name = f'C{row}:H{row}'
            worksheet.update(range_name, [values])
            
            print(f"行 {row} にデータを書き込みました")
            return True
            
        except Exception as e:
            print(f"スプレッドシート書き込みエラー: {e}")
            return False

def main():
    """メイン実行関数"""
    output_file = "input0718_04.txt"
    
    # 出力ファイルを初期化
    with open(output_file, 'w', encoding='utf-8') as f:
        f.write("商品データ抽出結果\n")
        f.write("=" * 50 + "\n")
        f.write(f"実行日時: {time.strftime('%Y-%m-%d %H:%M:%S')}\n\n")
    
    print("商品データ一括処理システムを開始します...")
    
    # 各コンポーネントの初期化
    extractor = ProductDataExtractor()
    sheets_processor = GoogleSheetsProcessor()  # 認証情報ファイルが必要な場合は引数で指定
    
    # スプレッドシートからURLを取得
    urls = sheets_processor.get_urls_from_column_b()
    
    if not urls:
        message = "処理するURLが見つかりませんでした。"
        print(message)
        with open(output_file, 'a', encoding='utf-8') as f:
            f.write(message + "\n")
        return
    
    message = f"{len(urls)} 件のURLを処理します..."
    print(message)
    with open(output_file, 'a', encoding='utf-8') as f:
        f.write(message + "\n\n")
    
    # 処理結果を記録
    successful_count = 0
    failed_count = 0
    
    # 各URLを処理
    for row, url in urls:
        print(f"\n処理中: 行 {row}")
        
        # 商品データを抽出
        product_data = extractor.extract_product_data(url)
        
        with open(output_file, 'a', encoding='utf-8') as f:
            f.write(f"行 {row}: {url}\n")
            
            if product_data:
                print(f"抽出成功: {product_data}")
                successful_count += 1
                
                # ファイルに詳細データを記録
                f.write("抽出成功:\n")
                for key, value in product_data.items():
                    f.write(f"  {key}: {value}\n")
                
                # スプレッドシートに書き込み
                if sheets_processor.write_product_data("シート1", row, product_data):
                    f.write("  スプレッドシート書き込み: 成功\n")
                else:
                    f.write("  スプレッドシート書き込み: 失敗\n")
            else:
                print(f"データ抽出に失敗しました: {url}")
                failed_count += 1
                f.write("データ抽出: 失敗\n")
            
            f.write("-" * 40 + "\n")
        
        # API制限を避けるため少し待機
        time.sleep(1)
    
    # 最終結果をファイルに記録
    final_message = f"\n処理が完了しました！\n成功: {successful_count}件, 失敗: {failed_count}件"
    print(final_message)
    
    with open(output_file, 'a', encoding='utf-8') as f:
        f.write("\n" + "=" * 50 + "\n")
        f.write("処理結果サマリー\n")
        f.write(f"成功: {successful_count}件\n")
        f.write(f"失敗: {failed_count}件\n")
        f.write(f"合計: {len(urls)}件\n")
        f.write(f"完了時刻: {time.strftime('%Y-%m-%d %H:%M:%S')}\n")
    
    print(f"\n結果は {output_file} に保存されました。")

if __name__ == "__main__":
    main()
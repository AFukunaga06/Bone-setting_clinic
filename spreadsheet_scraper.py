#!/usr/bin/env python3
import requests
from bs4 import BeautifulSoup
import re
from collections import defaultdict

def extract_google_sheets_data(url):
    """
    Google SheetsのURLからデータを抽出する
    """
    # Google SheetsのURLからsheet_idを取得
    sheet_id = re.search(r'/spreadsheets/d/([a-zA-Z0-9-_]+)', url).group(1)
    gid_match = re.search(r'gid=(\d+)', url)
    gid = gid_match.group(1) if gid_match else '0'
    
    # 試行するURL形式のリスト
    urls_to_try = [
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/export?format=csv&gid={gid}",
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/htmlview?gid={gid}",
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/export?format=html&gid={gid}",
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/pub?output=html&gid={gid}",
        url  # 元のURL
    ]
    
    for attempt_url in urls_to_try:
        try:
            print(f"試行中: {attempt_url}")
            
            headers = {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
            }
            response = requests.get(attempt_url, headers=headers)
            response.raise_for_status()
            
            print(f"レスポンス取得成功: {len(response.content)} bytes")
            
            # CSVフォーマットの場合
            if 'format=csv' in attempt_url:
                lines = response.text.split('\n')
                column_b_values = []
                for i, line in enumerate(lines[1:], start=2):  # 2行目から開始
                    if line.strip():
                        cols = line.split(',')
                        if len(cols) >= 2:  # B列が存在する場合
                            b_value = cols[1].strip().strip('"')  # B列の値
                            if b_value:
                                column_b_values.append(b_value)
                                print(f"行{i}: B列の値 = {b_value}")
                return column_b_values
            
            # HTMLフォーマットの場合
            soup = BeautifulSoup(response.content, 'html.parser')
            tables = soup.find_all('table')
            
            if not tables:
                print("テーブルが見つかりませんでした")
                continue
            
            # 最大のテーブルを使用
            table = max(tables, key=lambda t: len(t.find_all('tr')))
            rows = table.find_all('tr')
            
            column_b_values = []
            # B2セル（2列目、2行目）から開始してデータを抽出
            for row_idx, row in enumerate(rows[1:], start=2):  # 2行目から開始
                cells = row.find_all(['td', 'th'])
                
                if len(cells) >= 2:  # B列（2列目）が存在する場合
                    b_cell = cells[1]  # 0ベースなので1がB列
                    cell_text = b_cell.get_text(strip=True)
                    
                    if cell_text:
                        column_b_values.append(cell_text)
                        print(f"行{row_idx}: B列の値 = {cell_text}")
            
            if column_b_values:
                return column_b_values
                
        except Exception as e:
            print(f"URL {attempt_url} でエラー: {e}")
            continue
    
    print("すべてのURL形式で失敗しました")
    return []

def extract_product_from_url(url):
    """
    URLから商品情報を取得する
    """
    try:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
        }
        response = requests.get(url, headers=headers, timeout=10)
        response.raise_for_status()
        
        soup = BeautifulSoup(response.content, 'html.parser')
        page_text = soup.get_text()
        
        product_info = {}
        
        # JANコードを抽出
        jan_patterns = [
            r'JANコード[：:\s]*(\d+)',
            r'JAN[：:\s]*(\d+)',
            r'商品コード[：:\s]*(\d+)',
            r'(\d{13})',  # 13桁の数字
            r'(\d{8,14})'  # 8-14桁の数字
        ]
        
        for pattern in jan_patterns:
            match = re.search(pattern, page_text)
            if match:
                product_info['JANコード'] = match.group(1)
                break
        
        # ブランド名を抽出
        brand_patterns = [
            r'ブランド[名：:\s]*([^\n\r]+)',
            r'メーカー[名：:\s]*([^\n\r]+)',
            r'brand[：:\s]*([^\n\r]+)'
        ]
        
        for pattern in brand_patterns:
            match = re.search(pattern, page_text, re.IGNORECASE)
            if match:
                brand = match.group(1).strip()
                if brand and len(brand) < 100:
                    product_info['ブランド名'] = brand
                    break
        
        # 商品名を抽出
        product_name_patterns = [
            r'商品名[：:\s]*([^\n\r]+)',
            r'製品名[：:\s]*([^\n\r]+)',
            r'<title>([^<]+)</title>'
        ]
        
        for pattern in product_name_patterns:
            match = re.search(pattern, page_text if pattern != r'<title>([^<]+)</title>' else str(soup), re.IGNORECASE)
            if match:
                name = match.group(1).strip()
                if name and len(name) < 200:
                    product_info['商品名'] = name
                    break
        
        # 規格を抽出
        spec_patterns = [
            r'規格[：:\s]*([^\n\r]+)',
            r'型番[：:\s]*([^\n\r]+)',
            r'型式[：:\s]*([^\n\r]+)'
        ]
        
        for pattern in spec_patterns:
            match = re.search(pattern, page_text)
            if match:
                spec = match.group(1).strip()
                if spec and len(spec) < 100:
                    product_info['規格'] = spec
                    break
        
        # サイズを抽出
        size_patterns = [
            r'サイズ[：:\s]*([^\n\r]+)',
            r'商品サイズ[：:\s]*([^\n\r]+)',
            r'寸法[：:\s]*([^\n\r]+)'
        ]
        
        for pattern in size_patterns:
            match = re.search(pattern, page_text)
            if match:
                size = match.group(1).strip()
                if size and len(size) < 100:
                    product_info['商品サイズ'] = size
                    break
        
        # 重量を抽出
        weight_patterns = [
            r'重量[：:\s]*([^\n\r]+)',
            r'重さ[：:\s]*([^\n\r]+)'
        ]
        
        for pattern in weight_patterns:
            match = re.search(pattern, page_text)
            if match:
                weight = match.group(1).strip()
                if weight and len(weight) < 50:
                    product_info['重量'] = weight
                    break
        
        return product_info
        
    except Exception as e:
        print(f"URL {url} からの情報取得でエラー: {e}")
        return {}

def scrape_jan_code_product(jan_code):
    """
    JANコードを使って商品情報を検索する
    """
    # 複数の検索サイトを試す
    search_urls = [
        f"https://www.google.com/search?q=JANコード+{jan_code}+商品情報",
        f"https://www.google.com/search?q={jan_code}+商品",
    ]
    
    for search_url in search_urls:
        try:
            headers = {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
            }
            response = requests.get(search_url, headers=headers, timeout=10)
            response.raise_for_status()
            
            soup = BeautifulSoup(response.content, 'html.parser')
            
            # 検索結果からリンクを抽出
            links = soup.find_all('a', href=True)
            product_links = []
            
            for link in links:
                href = link['href']
                if any(domain in href for domain in ['amazon.co.jp', 'rakuten.co.jp', 'yahoo.co.jp', 'monotaro.com']):
                    if href.startswith('/url?q='):
                        href = href[7:].split('&')[0]
                    product_links.append(href)
            
            # 見つかった商品ページから情報を取得
            for product_url in product_links[:3]:  # 最初の3つのリンクを試す
                print(f"商品ページをスクレイピング中: {product_url}")
                product_info = extract_product_from_url(product_url)
                if product_info and len(product_info) > 1:  # JANコード以外の情報もある場合
                    product_info['JANコード'] = jan_code
                    return product_info
            
        except Exception as e:
            print(f"検索URL {search_url} でエラー: {e}")
            continue
    
    # 検索で見つからない場合、基本情報のみ返す
    return {'JANコード': jan_code}

def save_to_file(products, filename):
    """
    商品情報をファイルに保存する
    """
    with open(filename, 'w', encoding='utf-8') as f:
        for product in products:
            f.write("." * 40 + "\n")
            
            # 必須フィールド
            if 'JANコード' in product:
                f.write(f"JANコード    {product['JANコード']}\n")
            
            if 'ブランド名' in product:
                f.write(f"ブランド名    {product['ブランド名']}\n")
            
            # 任意フィールド
            optional_fields = ['商品名', '規格', '商品サイズ', '重量']
            for field in optional_fields:
                if field in product:
                    f.write(f"{field}    {product[field]}\n")
            
            f.write("." * 40 + "\n")

def main():
    # ユーザー指定のGoogle SheetsのURL
    spreadsheet_url = "https://docs.google.com/spreadsheets/d/1u86Whpi2aA9PUXWA-Z1-hi_W8Knq9hKBj2YfPUn7ays/edit?usp=sharing"
    
    # スプレッドシートからB列のデータを取得
    print("スプレッドシートからデータを取得中...")
    column_b_values = extract_google_sheets_data(spreadsheet_url)
    
    if not column_b_values:
        print("スプレッドシートからデータを取得できませんでした")
        return
    
    print(f"取得した値の数: {len(column_b_values)}")
    
    # 各値に対して商品情報を取得
    all_products = []
    
    for i, value in enumerate(column_b_values):
        print(f"\n処理中 ({i+1}/{len(column_b_values)}): {value}")
        
        if value.startswith('http'):
            # URLの場合
            product_info = extract_product_from_url(value)
        elif value.isdigit() and len(value) >= 8:
            # JANコードの場合
            product_info = scrape_jan_code_product(value)
        else:
            # その他のテキスト（直接商品情報が含まれている場合）
            product_info = parse_product_text(value)
        
        if product_info:
            all_products.append(product_info)
            print(f"取得した商品情報: {product_info}")
    
    # ファイルに保存
    output_filename = "input0718_01.txt"
    save_to_file(all_products, output_filename)
    print(f"\n商品情報を {output_filename} に保存しました")
    print(f"処理した商品数: {len(all_products)}")

def parse_product_text(text):
    """
    テキストから商品情報を解析する
    """
    info = {}
    
    patterns = {
        'JANコード': r'JANコード\s*[：:]\s*(\d+)',
        'ブランド名': r'ブランド名\s*[：:]\s*([^\n\r]+)',
        '商品名': r'商品名\s*[：:]\s*([^\n\r]+)',
        '規格': r'規格\s*[：:]\s*([^\n\r]+)',
        '商品サイズ': r'商品サイズ\s*[：:]\s*([^\n\r]+)',
        '重量': r'重量\s*[：:]*\s*([^\n\r]+)'
    }
    
    for field, pattern in patterns.items():
        match = re.search(pattern, text)
        if match:
            info[field] = match.group(1).strip()
    
    return info

if __name__ == "__main__":
    main()
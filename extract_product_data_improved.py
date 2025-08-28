import requests
from bs4 import BeautifulSoup
import re
from collections import defaultdict

def extract_google_sheets_data(url):
    """
    Google SheetsのURLからデータを抽出する
    """
    # 複数のURL形式を試す
    sheet_id = re.search(r'/spreadsheets/d/([a-zA-Z0-9-_]+)', url).group(1)
    gid_match = re.search(r'gid=(\d+)', url)
    gid = gid_match.group(1) if gid_match else '0'
    
    # 試行するURL形式のリスト
    urls_to_try = [
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/htmlview?gid={gid}",
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/export?format=html&gid={gid}",
        f"https://docs.google.com/spreadsheets/d/{sheet_id}/pub?output=html&gid={gid}",
        url  # 元のURL
    ]
    
    for attempt_url in urls_to_try:
        try:
            print(f"試行中: {attempt_url}")
            
            # スプレッドシートのHTMLを取得
            headers = {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
            }
            response = requests.get(attempt_url, headers=headers)
            response.raise_for_status()
            
            print(f"レスポンス取得成功: {len(response.content)} bytes")
            
            # HTMLをパース
            soup = BeautifulSoup(response.content, 'html.parser')
            
            # テーブルを探す（複数の方法で）
            tables = soup.find_all('table')
            print(f"見つかったテーブル数: {len(tables)}")
            
            if not tables:
                print("テーブルが見つかりませんでした")
                continue
            
            # 最大のテーブルを使用
            table = max(tables, key=lambda t: len(t.find_all('tr')))
            print(f"使用するテーブルの行数: {len(table.find_all('tr'))}")
            
            # 行データを取得
            rows = table.find_all('tr')
            
            # データを格納するリスト
            products = []
            jan_code_counts = defaultdict(int)
            
            # デバッグ: 最初の数行を表示
            print("\n最初の5行のデータ:")
            for i, row in enumerate(rows[:5]):
                cells = row.find_all(['td', 'th'])
                row_data = [cell.get_text(strip=True) for cell in cells]
                print(f"行{i+1}: {row_data}")
            
            # C2セル（3列目、2行目）から開始してデータを抽出
            for row_idx, row in enumerate(rows[1:], start=2):  # 2行目から開始
                cells = row.find_all(['td', 'th'])
                
                if len(cells) >= 3:  # C列（3列目）が存在する場合
                    # C列のデータを取得
                    c_cell = cells[2]  # 0ベースなので2がC列
                    cell_text = c_cell.get_text(strip=True)
                    
                    if cell_text:  # 空白でない場合
                        print(f"行{row_idx}のC列データ: {cell_text[:100]}...")
                        
                        # URLかJANコードかを判定
                        if cell_text.startswith('http'):
                            # URLの場合、そのページから商品情報を取得
                            product_info = extract_product_from_url(cell_text)
                        elif cell_text.isdigit() and len(cell_text) >= 8:
                            # JANコードの場合
                            product_info = {'JANコード': cell_text}
                        else:
                            # その他のテキストから商品情報を解析
                            product_info = parse_product_info(cell_text)
                        
                        if product_info and 'JANコード' in product_info:
                            jan_code = product_info['JANコード']
                            jan_code_counts[jan_code] += 1
                            product_info['row'] = row_idx
                            products.append(product_info)
                            print(f"商品データを抽出: {product_info}")
            
            if products:
                return products, jan_code_counts
            
        except Exception as e:
            print(f"URL {attempt_url} でエラー: {e}")
            continue
    
    # すべてのURLで失敗した場合
    print("すべてのURL形式で失敗しました")
    return [], {}

def extract_product_from_url(url):
    """
    URLから商品情報を取得する（改良版）
    """
    try:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
        }
        response = requests.get(url, headers=headers, timeout=10)
        response.raise_for_status()
        
        soup = BeautifulSoup(response.content, 'html.parser')
        
        # 商品情報を抽出するための複数のパターンを試す
        product_info = {}
        
        # HTMLの全テキストを取得
        page_text = soup.get_text()
        
        print(f"ページの一部テキスト: {page_text[:500]}...")
        
        # JANコードを抽出（改良版）
        jan_patterns = [
            r'JANコード[：:\s]*(\d+)',
            r'JAN[：:\s]*(\d+)',
            r'商品コード[：:\s]*(\d+)',
            r'コード[：:\s]*(\d{8,14})',
            r'(\b\d{13}\b)',  # 13桁の数字（境界文字で区切られた）
            r'(\b\d{8,14}\b)'  # 8-14桁の数字
        ]
        
        for pattern in jan_patterns:
            match = re.search(pattern, page_text)
            if match:
                jan_code = match.group(1)
                # 長さが適切なJANコードかチェック
                if 8 <= len(jan_code) <= 14:
                    product_info['JANコード'] = jan_code
                    print(f"JANコード発見: {jan_code}")
                    break
        
        # ブランド名を抽出（改良版）
        brand_patterns = [
            r'ブランド[名\s]*[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'メーカー[名\s]*[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'brand[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'製造元[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'会社[：:\s]*([^\n\r]+?)(?:\s|$)'
        ]
        
        # テーブルやリストから情報を抽出
        tables = soup.find_all('table')
        for table in tables:
            rows = table.find_all('tr')
            for row in rows:
                cells = row.find_all(['td', 'th'])
                if len(cells) >= 2:
                    key = cells[0].get_text(strip=True)
                    value = cells[1].get_text(strip=True)
                    
                    # ブランド名のチェック
                    if any(brand_key in key for brand_key in ['ブランド', 'メーカー', 'brand', '製造元']):
                        if value and len(value) < 100:
                            product_info['ブランド名'] = value
                            print(f"ブランド名発見（テーブル）: {value}")
                    
                    # 商品名のチェック
                    if any(name_key in key for name_key in ['商品名', '製品名', '品名', 'product', '名称']):
                        if value and len(value) < 200:
                            product_info['商品名'] = value
                            print(f"商品名発見（テーブル）: {value}")
                    
                    # 規格のチェック
                    if any(spec_key in key for spec_key in ['規格', '型番', '型式', 'model', 'type']):
                        if value and len(value) < 100:
                            product_info['規格'] = value
                            print(f"規格発見（テーブル）: {value}")
                    
                    # サイズのチェック
                    if any(size_key in key for size_key in ['サイズ', '寸法', 'size', '大きさ']):
                        if value and len(value) < 150:
                            product_info['商品サイズ'] = value
                            print(f"サイズ発見（テーブル）: {value}")
                    
                    # 重量のチェック
                    if any(weight_key in key for weight_key in ['重量', '重さ', 'weight']):
                        if value and len(value) < 50:
                            product_info['重量'] = value
                            print(f"重量発見（テーブル）: {value}")
        
        # パターンマッチングでも試行
        for pattern in brand_patterns:
            match = re.search(pattern, page_text, re.IGNORECASE)
            if match and 'ブランド名' not in product_info:
                brand = match.group(1).strip()
                if brand and len(brand) < 100:
                    product_info['ブランド名'] = brand
                    print(f"ブランド名発見（パターン）: {brand}")
                    break
        
        # 商品名を抽出（改良版）
        product_name_patterns = [
            r'商品名[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'製品名[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'品名[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'<title>([^<]+)</title>'
        ]
        
        for pattern in product_name_patterns:
            if '商品名' not in product_info:
                if pattern == r'<title>([^<]+)</title>':
                    match = re.search(pattern, str(soup), re.IGNORECASE)
                else:
                    match = re.search(pattern, page_text, re.IGNORECASE)
                if match:
                    name = match.group(1).strip()
                    if name and len(name) < 200:
                        product_info['商品名'] = name
                        print(f"商品名発見（パターン）: {name}")
                        break
        
        # 規格を抽出（改良版）
        spec_patterns = [
            r'規格[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'型番[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'型式[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'model[：:\s]*([^\n\r]+?)(?:\s|$)'
        ]
        
        for pattern in spec_patterns:
            if '規格' not in product_info:
                match = re.search(pattern, page_text, re.IGNORECASE)
                if match:
                    spec = match.group(1).strip()
                    if spec and len(spec) < 100:
                        product_info['規格'] = spec
                        print(f"規格発見（パターン）: {spec}")
                        break
        
        # サイズを抽出（改良版）
        size_patterns = [
            r'サイズ[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'商品サイズ[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'寸法[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'大きさ[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'size[：:\s]*([^\n\r]+?)(?:\s|$)'
        ]
        
        for pattern in size_patterns:
            if '商品サイズ' not in product_info:
                match = re.search(pattern, page_text, re.IGNORECASE)
                if match:
                    size = match.group(1).strip()
                    if size and len(size) < 150:
                        product_info['商品サイズ'] = size
                        print(f"サイズ発見（パターン）: {size}")
                        break
        
        # 重量を抽出（改良版）
        weight_patterns = [
            r'重量[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'重さ[：:\s]*([^\n\r]+?)(?:\s|$)',
            r'weight[：:\s]*([^\n\r]+?)(?:\s|$)'
        ]
        
        for pattern in weight_patterns:
            if '重量' not in product_info:
                match = re.search(pattern, page_text, re.IGNORECASE)
                if match:
                    weight = match.group(1).strip()
                    if weight and len(weight) < 50:
                        product_info['重量'] = weight
                        print(f"重量発見（パターン）: {weight}")
                        break
        
        print(f"URLから抽出した情報: {product_info}")
        return product_info
        
    except Exception as e:
        print(f"URL {url} からの情報取得でエラー: {e}")
        return {}

def parse_product_info(text):
    """
    セルのテキストから商品情報を抽出する
    """
    info = {}
    
    # 各フィールドのパターンを定義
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

def format_output(products, jan_code_counts, url):
    """
    結果をフォーマットして出力する
    """
    # JANコードが2個以上の商品がある場合のチェック
    multiple_products = {jan: count for jan, count in jan_code_counts.items() if count >= 2}
    
    if multiple_products:
        print("JANコードに対して2個以上の商品がある場合:")
        print(url)
        print()
        for jan_code, count in multiple_products.items():
            print(f"JANコード {jan_code}: {count}個の商品")
        return
    
    # 通常の出力
    for product in products:
        print("." * 40)
        
        # 必須フィールド
        if 'JANコード' in product:
            print(f"JANコード    {product['JANコード']}")
        
        if 'ブランド名' in product:
            print(f"ブランド名    {product['ブランド名']}")
        else:
            # JANコードだけの場合
            print("." * 40)
            continue
        
        # 任意フィールド
        optional_fields = ['商品名', '規格', '商品サイズ', '重量']
        for field in optional_fields:
            if field in product:
                print(f"{field}    {product[field]}")
        
        print("." * 40)

def main():
    url = "https://docs.google.com/spreadsheets/d/1o9skM58i8fJkYX_txWHu7ci55vJPa4IEAVkI6Ywsvew/edit?gid=0#gid=0"
    
    products, jan_code_counts = extract_google_sheets_data(url)
    
    if not products:
        print("商品データが見つかりませんでした")
        return
    
    format_output(products, jan_code_counts, url)

if __name__ == "__main__":
    main()
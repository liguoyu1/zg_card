#!/usr/bin/env python3
"""补齐 11 语言文案：占位键（值等于键名）、代码里在用但缺键的文案、非中文语言里混入的汉字。

跑法：python3 tools/fix_l10n.py   （同时写 Flutter 与 Godot 两套 l10n，保持单一来源）
"""
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
BASES = [ROOT / "assets" / "l10n", ROOT.parent / "assets" / "l10n"]
LANGS = ["zh", "zh_TW", "en", "ja", "de", "es", "fr", "ru", "th", "ms", "fil"]

KEYS = [
    "bp.xp_progress", "general.back", "general.no", "general.yes", "leaderboard.empty",
    "leaderboard.name", "pack.gold_not_enough", "pack.pack_epic", "pack.pack_epic_short",
    "pack.pack_legendary", "pack.pack_legendary_short", "pack.pack_normal",
    "pack.pack_normal_short", "pack.pack_rare", "pack.pack_rare_short", "roguelite.deck",
    "roguelite.equip", "roguelite.fail", "roguelite.gold", "roguelite.hp",
    "roguelite.level_up", "roguelite.loot", "roguelite.map", "roguelite.next",
    "roguelite.no_cards", "roguelite.pick_card", "roguelite.start", "shop.buy_gold",
    "shop.gold_insufficient", "shop.language", "shop.login", "shop.out", "shop.skin",
    "shop.skin_coming_soon", "shop.sound_off", "shop.sound_on", "achievement.filter_all",
    "adventure.cleared", "adventure.locked", "adventure.start", "bp.reward_cardback",
    "bp.reward_skin", "common.close", "common.name", "game.choose_attack_target",
    "game.choose_target", "game.deck", "game.discover", "game.draw", "game.matches",
    "game.mulligan", "game.reward_hint", "game.streak", "game.weapon_attack",
    "game.win_rate", "game.wins", "general.about", "general.audio", "general.music",
    "general.settings", "general.sfx", "hero_select.pick", "home.stats",
    "leaderboard.max_rank", "leaderboard.streak", "shop.btn_buy_pack", "shop.btn_pack",
    "shop.confirm_buy", "shop.dust", "shop.gem", "shop.insufficient", "shop.pack_desc",
    "shop.pack_odds", "shop.pack_open_title", "shop.pack_title",
]

V = {}

V["zh"] = """战令进度|返回|否|是|暂无排行数据|名称|金币不足|史诗卡|史诗|传说卡|传说|普通卡|普通|
稀有卡|稀有|牌组|装备|失败|金币|生命|升级|战利品|地图|继续|没有可选的卡|选择卡牌|开始|
购买金币|金币不足|语言|登录|已拥有|皮肤|皮肤即将上线|静音|声音开|全部|已通关|未解锁|开始冒险|
卡背|皮肤|关闭|名称|选择攻击目标|选择目标|牌组|发现|抽牌|场次|换牌|奖励|连胜|武器攻击|胜率|
胜场|关于|音频|音乐|设置|音效|选择|战绩|最高段位|连胜|购买卡包|卡包|确认购买|奥术之尘|宝石|
余额不足|内含五张随机卡牌|概率公示|开包|卡包"""

V["zh_TW"] = """戰令進度|返回|否|是|暫無排行資料|名稱|金幣不足|史詩卡|史詩|傳說卡|傳說|普通卡|普通|
稀有卡|稀有|牌組|裝備|失敗|金幣|生命|升級|戰利品|地圖|繼續|沒有可選的卡|選擇卡牌|開始|
購買金幣|金幣不足|語言|登入|已擁有|造型|造型即將上線|靜音|音效開|全部|已通關|未解鎖|開始冒險|
卡背|造型|關閉|名稱|選擇攻擊目標|選擇目標|牌組|發現|抽牌|場次|換牌|獎勵|連勝|武器攻擊|勝率|
勝場|關於|音訊|音樂|設定|音效|選擇|戰績|最高段位|連勝|購買卡包|卡包|確認購買|奧術之塵|寶石|
餘額不足|內含五張隨機卡牌|機率公示|開包|卡包"""

V["en"] = """Battle pass progress|Back|No|Yes|No ranking data yet|Name|Not enough gold|
Epic card|Epic|Legendary card|Legendary|Common card|Common|Rare card|Rare|Deck|Equip|
Defeat|Gold|Health|Level up|Loot|Map|Continue|No cards available|Pick a card|Start|
Buy gold|Not enough gold|Language|Sign in|Owned|Skin|Skins coming soon|Sound off|Sound on|
All|Cleared|Locked|Start adventure|Card back|Skin|Close|Name|Choose an attack target|
Choose a target|Deck|Discover|Draw|Matches|Mulligan|Reward|Win streak|Weapon attack|Win rate|
Wins|About|Audio|Music|Settings|Sound effects|Select|Record|Highest rank|Best streak|
Buy packs|Packs|Confirm purchase|Arcane dust|Gems|Not enough currency|
Contains five random cards|Drop rates|Opening|Card packs"""

V["ja"] = """バトルパス進捗|戻る|いいえ|はい|ランキングデータなし|名前|ゴールド不足|エピックカード|
エピック|レジェンドカード|レジェンド|ノーマルカード|ノーマル|レアカード|レア|デッキ|装備|敗北|
ゴールド|体力|レベルアップ|戦利品|マップ|続ける|選べるカードがありません|カードを選ぶ|開始|
ゴールドを購入|ゴールド不足|言語|ログイン|所持済み|スキン|スキンは近日公開|消音|音あり|すべて|
クリア済み|ロック中|冒険を開始|カード裏面|スキン|閉じる|名前|攻撃対象を選択|対象を選択|デッキ|
発見|ドロー|対戦数|マリガン|報酬|連勝|武器攻撃|勝率|勝利数|このアプリについて|オーディオ|
音楽|設定|効果音|選択|戦績|最高ランク|最高連勝|カードパックを購入|カードパック|購入を確定|
アルケインダスト|ジェム|通貨が足りません|ランダムなカード5枚入り|提供割合|開封|カードパック"""

V["de"] = """Pass-Fortschritt|Zurück|Nein|Ja|Noch keine Ranglistendaten|Name|Nicht genug Gold|
Epische Karte|Episch|Legendäre Karte|Legendär|Gewöhnliche Karte|Gewöhnlich|Seltene Karte|
Selten|Deck|Ausrüsten|Niederlage|Gold|Leben|Aufstieg|Beute|Karte|Weiter|
Keine Karten verfügbar|Karte wählen|Start|Gold kaufen|Nicht genug Gold|Sprache|Anmelden|
Bereits vorhanden|Skin|Skins folgen bald|Ton aus|Ton an|Alle|Abgeschlossen|Gesperrt|
Abenteuer starten|Kartenrücken|Skin|Schließen|Name|Angriffsziel wählen|Ziel wählen|Deck|
Entdecken|Ziehen|Partien|Kartenwechsel|Belohnung|Siegesserie|Waffenangriff|Siegquote|Siege|
Über|Audio|Musik|Einstellungen|Effekte|Wählen|Bilanz|Höchster Rang|Beste Serie|
Kartenpakete kaufen|Kartenpakete|Kauf bestätigen|Arkaner Staub|Edelsteine|Nicht genug Währung|
Enthält fünf zufällige Karten|Drop-Raten|Öffnen|Kartenpakete"""

V["es"] = """Progreso del pase|Volver|No|Sí|Aún no hay datos de clasificación|Nombre|Oro insuficiente|
Carta épica|Épica|Carta legendaria|Legendaria|Carta común|Común|Carta rara|Rara|Mazo|Equipar|
Derrota|Oro|Vida|Subir de nivel|Botín|Mapa|Continuar|No hay cartas disponibles|
Elegir una carta|Empezar|Comprar oro|Oro insuficiente|Idioma|Iniciar sesión|En posesión|Aspecto|
Aspectos muy pronto|Silencio|Sonido activado|Todo|Completado|Bloqueado|Empezar aventura|
Dorso de carta|Aspecto|Cerrar|Nombre|Elegir objetivo de ataque|Elegir objetivo|Mazo|Descubrir|
Robar|Partidas|Cambio de cartas|Recompensa|Racha de victorias|Ataque de arma|
Porcentaje de victorias|Victorias|Acerca de|Audio|Música|Ajustes|Efectos|Elegir|Historial|
Rango más alto|Mejor racha|Comprar sobres|Sobres|Confirmar compra|Polvo arcano|Gemas|
Moneda insuficiente|Contiene cinco cartas aleatorias|Probabilidades|Abrir|Sobres de cartas"""

V["fr"] = """Progression du pass|Retour|Non|Oui|Aucune donnée de classement|Nom|Or insuffisant|
Carte épique|Épique|Carte légendaire|Légendaire|Carte commune|Commune|Carte rare|Rare|Deck|
Équiper|Défaite|Or|Vie|Niveau supérieur|Butin|Carte|Continuer|Aucune carte disponible|
Choisir une carte|Commencer|Acheter de l'or|Or insuffisant|Langue|Connexion|Déjà possédé|
Apparence|Apparences bientôt disponibles|Son coupé|Son activé|Tout|Terminé|Verrouillé|
Commencer l'aventure|Dos de carte|Apparence|Fermer|Nom|Choisir une cible d'attaque|
Choisir une cible|Deck|Découvrir|Piocher|Parties|Échange de cartes|Récompense|
Série de victoires|Attaque d'arme|Taux de victoire|Victoires|À propos|Audio|Musique|Réglages|
Effets sonores|Choisir|Bilan|Meilleur rang|Meilleure série|Acheter des paquets|Paquets|
Confirmer l'achat|Poussière arcanique|Gemmes|Monnaie insuffisante|Contient cinq cartes aléatoires|
Taux d'obtention|Ouverture|Paquets de cartes"""

V["ru"] = """Прогресс пропуска|Назад|Нет|Да|Пока нет данных рейтинга|Имя|Недостаточно золота|
Эпическая карта|Эпическая|Легендарная карта|Легендарная|Обычная карта|Обычная|Редкая карта|
Редкая|Колода|Экипировать|Поражение|Золото|Здоровье|Новый уровень|Добыча|Карта|Далее|
Нет доступных карт|Выберите карту|Начать|Купить золото|Недостаточно золота|Язык|Войти|
Уже есть|Облик|Облики скоро появятся|Звук выключен|Звук включён|Все|Пройдено|Закрыто|
Начать приключение|Рубашка карты|Облик|Закрыть|Имя|Выберите цель атаки|Выберите цель|Колода|
Обнаружить|Взять карту|Матчи|Замена карт|Награда|Серия побед|Атака оружием|Процент побед|
Победы|О программе|Звук|Музыка|Настройки|Эффекты|Выбрать|Статистика|Высший ранг|
Лучшая серия|Купить наборы|Наборы|Подтвердить покупку|Тайная пыль|Кристаллы|
Недостаточно средств|Внутри пять случайных карт|Шансы выпадения|Открытие|Наборы карт"""

V["th"] = """ความคืบหน้าพาส|กลับ|ไม่|ใช่|ยังไม่มีข้อมูลอันดับ|ชื่อ|ทองไม่พอ|การ์ดมหากาพย์|มหากาพย์|
การ์ดในตำนาน|ในตำนาน|การ์ดธรรมดา|ธรรมดา|การ์ดหายาก|หายาก|เด็ค|สวมใส่|พ่ายแพ้|ทอง|พลังชีวิต|
เลเวลอัป|ของรางวัล|แผนที่|ต่อไป|ไม่มีการ์ดให้เลือก|เลือกการ์ด|เริ่ม|ซื้อทอง|ทองไม่พอ|ภาษา|
เข้าสู่ระบบ|มีอยู่แล้ว|สกิน|สกินเร็ว ๆ นี้|ปิดเสียง|เปิดเสียง|ทั้งหมด|ผ่านแล้ว|ล็อกอยู่|
เริ่มการผจญภัย|หลังการ์ด|สกิน|ปิด|ชื่อ|เลือกเป้าหมายโจมตี|เลือกเป้าหมาย|เด็ค|ค้นพบ|จั่วการ์ด|
แมตช์|เปลี่ยนการ์ด|รางวัล|ชนะติดต่อกัน|โจมตีด้วยอาวุธ|อัตราชนะ|ชนะ|เกี่ยวกับ|เสียง|เพลง|
ตั้งค่า|เอฟเฟกต์เสียง|เลือก|สถิติ|อันดับสูงสุด|สถิติชนะติด|ซื้อแพ็กการ์ด|แพ็กการ์ด|ยืนยันการซื้อ|
ผงเวท|อัญมณี|เงินไม่พอ|มีการ์ดสุ่มห้าใบ|อัตราการออก|เปิดแพ็ก|แพ็กการ์ด"""

V["ms"] = """Kemajuan pas|Kembali|Tidak|Ya|Tiada data kedudukan lagi|Nama|Emas tidak cukup|
Kad epik|Epik|Kad legenda|Legenda|Kad biasa|Biasa|Kad jarang|Jarang|Dek|Pakai|Kalah|Emas|
Nyawa|Naik tahap|Rampasan|Peta|Teruskan|Tiada kad tersedia|Pilih kad|Mula|Beli emas|
Emas tidak cukup|Bahasa|Log masuk|Sudah dimiliki|Rupa|Rupa akan datang|Bunyi mati|
Bunyi hidup|Semua|Selesai|Berkunci|Mula pengembaraan|Belakang kad|Rupa|Tutup|Nama|
Pilih sasaran serangan|Pilih sasaran|Dek|Temui|Cabut|Perlawanan|Tukar kad|Ganjaran|
Rentetan kemenangan|Serangan senjata|Kadar menang|Kemenangan|Perihal|Audio|Muzik|Tetapan|
Kesan bunyi|Pilih|Rekod|Pangkat tertinggi|Rentetan terbaik|Beli pek|Pek|Sahkan pembelian|
Debu arkanum|Permata|Mata wang tidak cukup|Mengandungi lima kad rawak|Kadar keluaran|
Pembukaan|Pek kad"""

V["fil"] = """Pag-unlad ng pass|Bumalik|Hindi|Oo|Wala pang data ng ranggo|Pangalan|
Kulang ang ginto|Epic na card|Epic|Legendary na card|Legendary|Karaniwang card|Karaniwan|
Bihirang card|Bihira|Deck|Isuot|Talon|Ginto|Buhay|Level up|Loot|Mapa|Magpatuloy|
Walang available na card|Pumili ng card|Simulan|Bumili ng ginto|Kulang ang ginto|Wika|
Mag-sign in|Pag-aari na|Balat|Malapit nang dumating ang balat|Naka-mute|May tunog|Lahat|
Tapos na|Nakakandado|Simulan ang pakikipagsapalaran|Likod ng card|Balat|Isara|Pangalan|
Pumili ng target ng atake|Pumili ng target|Deck|Tumuklas|Bumunot|Mga laban|Palit ng card|
Gantimpala|Sunod-sunod na panalo|Atake ng sandata|Rate ng panalo|Panalo|Tungkol|Audio|
Musika|Mga setting|Tunog|Piliin|Rekord|Pinakamataas na ranggo|Pinakamahusay na sunod|
Bumili ng pack|Mga pack|Kumpirmahin ang pagbili|Arcane dust|Mga hiyas|Kulang ang pera|
May limang random na card|Mga rate ng paglabas|Pagbubukas|Mga pack ng card"""

# 战役地图上的国名：原本只有中文，英文/日文之外的语言会混进汉字
KINGDOMS = [
    "H_B001", "H_B002", "H_B003", "H_D001", "H_D002", "H_D003", "H_F001", "H_F002",
    "H_F003", "H_M001", "H_M002", "H_M003", "H_R001", "H_R002", "H_R003", "H_Y001",
    "H_Y002", "H_Y003", "H_Z001", "H_Z002", "H_Z003",
]
KINGDOM_PINYIN = ["Qi", "Wei", "Zhao", "Chu", "Song", "Zheng", "Qin", "Han", "Han",
                  "Song", "Lu", "Wei", "Lu", "Zou", "Zhao", "Qi", "Qi", "Wei",
                  "Zhou", "Wei", "Wei"]
KINGDOM_JA = ["斉", "衛", "趙", "楚", "宋", "鄭", "秦", "韓", "韓", "宋", "魯", "衛",
              "魯", "鄒", "趙", "斉", "斉", "魏", "周", "魏", "衛"]
KINGDOM_TH = ["ฉี", "เหวย", "เจ้า", "ฉู่", "ซ่ง", "เจิ้ง", "ฉิน", "หาน", "หาน", "ซ่ง",
              "หลู่", "เหวย", "หลู่", "จู", "เจ้า", "ฉี", "ฉี", "เว่ย", "โจว", "เว่ย",
              "เหวย"]

# 中文缺的 8 条卡牌描述（英文已有，按中文既有写法补）
ZH_CARD_DESC = {
    "card.N001.description": "嘲讽",
    "card.N005.description": "战吼：对一个敌方随从造成1点伤害",
    "card.N008.description": "嘲讽",
    "card.N009.description": "战吼：对敌方英雄造成1点伤害",
    "card.N013.description": "战吼：使一个友方随从获得+1/+1",
    "card.N017.description": "战吼：本回合使一个友方随从获得+2攻击力",
    "card.NW001.description": "战吼：造成1点伤害",
    "card.NW002.description": "战吼：获得+1攻击力",
}
ZH_TW_CARD_DESC = {
    "card.N001.description": "嘲諷",
    "card.N005.description": "戰吼：對一個敵方手下造成1點傷害",
    "card.N008.description": "嘲諷",
    "card.N009.description": "戰吼：對敵方英雄造成1點傷害",
    "card.N013.description": "戰吼：使一個友方手下獲得+1/+1",
    "card.N017.description": "戰吼：本回合使一個友方手下獲得+2攻擊力",
    "card.NW001.description": "戰吼：造成1點傷害",
    "card.NW002.description": "戰吼：獲得+1攻擊力",
}


def parse(block: str) -> list:
    raw = [item.strip() for item in re.split(r"[|\n]", block)]
    return [item for item in raw if item != ""]


def main() -> None:
    for lang in LANGS:
        values = parse(V[lang])
        if len(values) != len(KEYS):
            raise SystemExit(f"{lang}: 译文字数 {len(values)} != 键数 {len(KEYS)}")
        patch = dict(zip(KEYS, values))
        if lang in ("de", "es", "fr", "ru", "ms", "fil"):
            for hid, name in zip(KINGDOMS, KINGDOM_PINYIN):
                patch[f"hero.{hid}.kingdom"] = name
        elif lang == "ja":
            for hid, name in zip(KINGDOMS, KINGDOM_JA):
                patch[f"hero.{hid}.kingdom"] = name
        elif lang == "th":
            for hid, name in zip(KINGDOMS, KINGDOM_TH):
                patch[f"hero.{hid}.kingdom"] = name
        if lang == "zh":
            patch.update(ZH_CARD_DESC)
        if lang == "zh_TW":
            patch.update(ZH_TW_CARD_DESC)

        for base in BASES:
            path = base / f"{lang}.json"
            data = json.loads(path.read_text())
            data.update(patch)
            path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
        print(f"{lang}: +{len(patch)}")


if __name__ == "__main__":
    main()
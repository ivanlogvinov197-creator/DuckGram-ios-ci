"""Index Premium surfaces and distinguish modified files from genuine server-side gates."""
import argparse
import csv
from pathlib import Path
import re
import subprocess

TERMS = re.compile(r'\b(?:[a-zA-Z_]*premium\w*|(?:can|is)(?:Use)?(?:StealthMode|BoostAvailable|StoryPostingAvailable)|max(?:FoldersCount|FavedStickerCount|SavedGifCount|PinnedChatCount|UploadFileParts|PublicLinks|ReactionsPerMessage))\b', re.I)
CONTROL = re.compile(r'\b(?:guard|if|switch|while|return|case|filter|isLocked|isDisabled|allows|guarded)\b|(?:make|display|present|open|push)Premium|\?')
AREAS = [
    ('Папки и метки чатов',r'Folder|ChatListFilter|ChatListNode|ChatListV2PageData'),
    ('Business и быстрые ответы',r'Business|Greeting|AwayMessage|QuickReply|Shortcut'),
    ('Настройки приватности',r'Privacy|ArchiveSettings|CopyProtection|ReadTime'),
    ('Цвета, статусы, значки и QR',r'Appearance|Apperance|Profile|PeerInfo|NameColor|ThemeSettings|Avatar|QrStudio|EmojiStatus'),
    ('Эмодзи, стикеры и эффекты',r'Sticker|Emoji|EntityKeyboard|Effects'),
    ('Реакции и метки сообщений',r'Reaction|Tag|ChatSearchTitle|MessageContextMenu'),
    ('Перевод, голос и ИИ',r'Translat|Speech|Dictation|Language|Localization|TextProcessing|InteractiveFile|InteractiveInstantVideo'),
    ('Истории и редакторы',r'Stor(y|ies)|Editor|VideoGallery|RichText|Camera|Wallpaper'),
    ('Подарки, Stars и бусты',r'Gift|Boost|Stars|Giveaway'),
    ('Подписка и лимиты Telegram',r'Premium|Limit|OldChannels|SynchronizeSaved|UserLimits'),
    ('Каналы и боты',r'Channel|Bot|WebApp|ChatListSearch'),
    ('Права собеседников',r'PeerSelection|Contact|Invite|AddMember|AddPeer|RequiredToContact'),
    ('Списки задач',r'Todo|Checklist'),
    ('Чаты и отправка',r'Chat|Message|Input|MediaPicker|SendAs|ShareScreen'),
    ('Конфигурация, другие экраны и модели',r'.'),
]


def index(root, baseline, dest):
    root = Path(root) / 'submodules'
    baseline = Path(baseline) / 'submodules'
    paths = subprocess.check_output(['rg','--files','-g','*.swift','-g','!**/Tests/**'], cwd=root).decode().splitlines()
    rows = []
    changed = []
    hits = set()
    for rel in sorted(paths):
        path = root / rel
        new = path.read_text(encoding='utf-8-sig',errors='replace')
        oldpath = baseline / rel
        old = oldpath.read_text(encoding='utf-8-sig',errors='replace') if oldpath.is_file() else ''
        edited = new != old
        if edited:
            changed.append(rel)
        if not TERMS.search(old):
            continue
        area = next(name for name,pattern in AREAS if re.search(pattern,path.stem,re.I))
        for number,line in enumerate(old.splitlines(),1):
            line = line.strip()
            if not line or line.startswith(('//','import ','internal import ','public import ','*')): continue
            result = TERMS.search(line)
            if result is None: continue
            hits.add(rel)
            rows.append([area,Path(rel).as_posix(),number,result.group(),'условие или переход' if CONTROL.search(line) else 'свойство, текст или данные','да' if edited else 'нет'])
    dest.mkdir(exist_ok=True,parents=True)
    with (dest/'Premium-13.5.csv').open('w',encoding='utf-8-sig',newline='') as output:
        writer=csv.writer(output,delimiter=';')
        writer.writerow(['Область по имени файла','Путь от submodules','Строка до патча','Идентификатор','Вид совпадения','Файл изменён'])
        writer.writerows(rows)
    (dest/'changes.txt').write_text('\n'.join(Path(p).as_posix() for p in changed),encoding='utf-8')
    print(f'Indexed {len(paths)} Swift files, {len(hits)} with mentions, {len(rows)} matches; {len(changed)} files differ from baseline.')
    for area,_ in AREAS:
        area_paths = {row[1] for row in rows if row[0]==area}
        patched = {row[1] for row in rows if row[0]==area and row[5]=='да'}
        print(area,len(patched),len(area_paths))


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for arg in ['root','baseline','dest']: parser.add_argument(arg,type=Path)
    index(**vars(parser.parse_args()))

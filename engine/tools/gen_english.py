"""English words that Telex spoils and that no Vietnamese word is typed like: more, post, root, array.
With a _ at the end: a Vietnamese word is typed like it, but not in front of _ ( or [ : list_items, max(a, b), list[0], nor as a
command: /cost.
usage: gen_english.py <vietkey> <syllables in Telex keys> <en frequency list> <out.rs>
Build <vietkey> with an empty WORDS first: a word that comes out right is left out of the list.
The frequency list is github.com/hermitdave/FrequencyWords (en_50k.txt, content CC BY-SA 4.0)."""
import collections, re, subprocess, sys, tempfile

# What programmers type and subtitles do not have.
TECH = """addr admins apis args arrays async autosave aws backoff bools bytes cassandra coffeescript config cors cpus css diffs diffutils dirs
dns docs dose env envs errno exports gpus grpc https ids ios ips iso isp issn json jsx kafka karma keepalive kubectl logs loops macos maps
metas mixins mongodb nas nodejs npmjs nums offset offsets oss params parser parsers perms photo pos posix posts props proto pubsub regex repo
repos repositories roots rpc rss rsync rx sass scss sdks sass seeds semver serde setup sms specs ssr sso stats sudoers sys sysctl syslog teardown
tmux toml tsx uefi usr utils vars vars vms vps vscode websockets xargs xls xlsx xterm xss yaml zod zsh boot reboot root rootless keep deep loop meet retest burst
data metadata database dataset datastore wifi wiki param sapa dest desc reuse wto wc kw vw awk
disc misc pics poems oems risc mics nics tics ics chics""".split()
NAMES = """addr arr bus cas cos def des dir dis dist docs exec exp ext gas gif gis has his host hosts is as us os if of or iter jar lars list lists max mes
min mis mix nas obj opts pas par per ptr pos pres prev ref refs req res rest sar ser sin std str sus tar tars test tests tex txt vars var ver vis""".split()
# Written far more often than the word that Telex makes of them: ủ, tét (tets still gives it), bút (buts), víu (vius), tẻm (temr).
WINS = {'usr', 'test', 'burst', 'virus', 'term'}
# đ is a word of its own, kô a way to write không, and four are ways to write ẽ, hops, per and usr. The engine forgets the y of
# yves: an app may have taken it as a command.
NOT = {'aa', 'aw', 'dd', 'er', 'ox', 'wi', 'koo', 'ex', 'hoops', 'peer', 'ussr', 'yves'}

# In no dictionary, but people write them: đồ lỏ, gái gú, ho hó, nem tré, tía pá, vui hén.
SPOKEN = {'lỏ', 'gú', 'hó', 'tré', 'pá', 'hén'}

def screens(vietkey, method, words):
    """What the words look like after a space."""
    with tempfile.NamedTemporaryFile('w', suffix='.tsv', encoding='utf-8') as cases, tempfile.NamedTemporaryFile('r', encoding='utf-8') as out:
        cases.write(''.join(f'w\t\t{w} \n' for w in words)); cases.flush()
        subprocess.run([vietkey, 'replay', method, cases.name, out.name], check=True)
        return [l.rstrip('\n').split('\t')[-1].split(' ', 3)[3].rstrip(' ') for l in out]

def main(vietkey, syllables, frequency, out):
    english = collections.OrderedDict()
    for line in open(frequency, encoding='utf-8'):
        word, n = line.split()
        if re.fullmatch('[a-z]{2,14}', word): english[word] = int(n)
    total = sum(english.values())
    vietnamese = set(screens(vietkey, 'telex', open(syllables, encoding='utf-8').read().split())) | SPOKEN
    words = dict.fromkeys([w for w, n in english.items() if n / total * 1e6 >= 1] + TECH + NAMES)
    keep, names = set(), {w for w, n in english.items() if n / total * 1e6 >= 20} | set(NAMES)
    for method in ('simple1', 'telex'):
        for word, screen in zip(words, screens(vietkey, method, words)):
            if screen == word or word in NOT: continue
            if screen in vietnamese and word not in WINS:
                if word in names: keep.add(word + '_')
                continue
            # off: the last key typed twice takes the mark back
            if screen.isascii() and (word[-1] == word[-2] or english.get(word, 0) < 5 * english.get(screen, 0)): continue
            keep.add(word)
    # "or" is only a grunt in Vietnamese; the other grunts (is: í, as: á) are written now and then
    keep |= {w + '_' for w in ('is', 'as', 'us', 'os', 'if', 'of')}
    # The last key typed twice, but nobody means pas, les, mis, bos, gues or ww
    keep |= {'pass', 'less', 'miss', 'boss', 'guess', 'www'}
    rows = [f'"{w}",' for w in sorted(keep, key=str.encode)]
    text = ''
    for row in rows:
        text += ('\n    ' if len(text) - text.rfind('\n') + len(row) > 150 or not text else ' ') + row
    open(out, 'w', encoding='utf-8').write(f"""//! English words that Telex spoils: with a _ only as names, in front of _ ( or [ and in /cost. Written by tools/gen_english.py.

pub fn has(word: &[u8]) -> bool {{
    WORDS.binary_search_by(|w| w.as_bytes().cmp(word)).is_ok()
}}

pub static WORDS: [&str; {len(keep)}] = [{text}
];
""")
    print(sum(w[-1] != '_' for w in keep), 'words,', sum(w[-1] == '_' for w in keep), 'names')

main(*sys.argv[1:])

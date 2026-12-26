#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Read the live amd64 beta feed in isolation, independent of installed versions."""
import concurrent.futures, csv, gzip, hashlib, os, pathlib, re, subprocess, sys, tempfile, time
from pathlib import Path
base = "https://infiltrator-projects.github.io/Infiltrator-Repository"
input_path = Path(__file__).resolve().with_name("expected-versions.tsv")
work = Path(sys.argv[1]).resolve()
guest = "--guest" in sys.argv
work.mkdir(exist_ok=True,parents=True)
os.chdir(work)
os.environ['LC_ALL'] = 'C'

def fetch(name, target):
    subprocess.run(["curl", "-fsSL", "--max-time", "80", "--retry", "4", base + "/" + name, "-o", target], check=True)

def output(*args, **kw):
    return subprocess.check_output(args,text=True, **kw)

def digest(data):
    return hashlib.sha256(data).hexdigest()

with input_path.open() as stream:
    expected = {name:(repo,version,file,sha) for name,repo,version,file,sha in csv.reader(stream,delimiter="\t")}
assert len(expected)==104
empty=Path('empty')
empty.mkdir(exist_ok=True)
Path('status').write_text('')
Path('lists/partial').mkdir(exist_ok=True,parents=True)
Path('sources.list').write_text(f'deb [arch=amd64] {base} beta main\n')
head='lists/infiltrator-projects.github.io_Infiltrator-Repository_dists_beta_'
for i in range(5):
    query=f'?audit={int(time.time())}'
    fetch("dists/beta/Release"+query,"Release")
    fetch("dists/beta/main/binary-amd64/Packages.gz"+query,"Packages.gz")
    data=gzip.decompress(Path("Packages.gz").read_bytes())
    if re.search(r"^ *"+digest(data)+r" +"+str(len(data))+r" +main/binary-amd64/Packages$",Path("Release").read_text(),re.M):
        break
    time.sleep(10)
else:
    raise RuntimeError("Deployed Release and Packages differ")
print('Packages SHA256',digest(data),flush=True)
Path(head+"main_binary-amd64_Packages").write_bytes(data)
Path(head+"Release").write_bytes(Path('Release').read_bytes())
conf=f'''Dir::Etc::sourcelist "{work}/sources.list";
Dir::Etc::sourceparts "{work}/empty";
Dir::State::lists "{work}/lists";
Dir::Cache::pkgcache "";
Dir::Cache::srcpkgcache "";
'''
Path('base.conf').write_text(conf+f'Dir::State::status "{work}/status";\n')
Path('installed.conf').write_text(conf)
def policy(mode):
    text=output("apt-cache","policy",*expected,env=dict(os.environ,APT_CONFIG=str(work/(mode+'.conf'))))
    Path(mode+'-policy').write_text(text)
    return dict(re.findall(r'^(\S+):\n +Installed: .*\n +Candidate: (\S+)', text, re.M))
bare=policy('base')
records={}
for block in data.decode().strip().split('\n\n'):
    fields = dict(line.split(': ',1) for line in block.splitlines() if ': ' in line and not line[0].isspace())
    key=(fields['Package'],fields['Version'])
    if key[0] in expected and key[1]==bare.get(key[0]):
        assert key not in records, key
        records[key]=fields

def verify(name):
    repo, version, filename, sha=expected[name]
    actual=bare.get(name,'absent')
    f=records.get((name,actual))
    if not f or version!=actual:
        return 'absent' if not f else 'version mismatch'
    if f['Filename'].removeprefix('./')!='pool/main/'+filename or f['SHA256']!=sha or f['Architecture']!='amd64':
        return 'index mismatch'
    if not guest:
        with tempfile.TemporaryDirectory() as temp:
            deb=Path(temp)/filename
            fetch('pool/main/'+filename,deb)
            if digest(deb.read_bytes())!=sha or deb.stat().st_size!=int(f['Size']):
                return 'download mismatch'
            for key,val in [('Package',name),('Version',version),('Architecture','amd64')]:
                if output('dpkg-deb','-f',str(deb),key).strip()!=val:
                    return 'control mismatch'
            if name=='infiltrator-filesystem-vmfs6':
                listing=output('dpkg-deb','-c',str(deb))
                Path("vmfs6-files").write_text(listing)
                assert [x.split()[-1] for x in listing.splitlines() if not x.startswith('d')]==['./System/Resources/Documentation/Filesystem-VMFS6.pdf']
    return 'verified'

with concurrent.futures.ThreadPoolExecutor(max_workers=5) as executor:
    results=dict(zip(expected,executor.map(verify,expected)))
installed={}
candidates={}
updates=set()
built={}
if guest:
    assert os.geteuid()==0 and Path('/etc/hostname').read_text().strip()=='ios-vm'
    candidates=policy('installed')
    for row in output('dpkg-query','-W','-f=${binary:Package}\t${Version}\t${Status}\t${X-Infiltrator-Native-Version}\n').splitlines():
        name,version,flag,native=row.split('\t')
        name=name.removesuffix(':amd64')
        if name in expected and flag=='install ok installed':
            installed[name]=version
            built[name]=native
    path=Path('/boot/efi/EFI/InfiltratorOS/BOOT/BOOTX64.EFI')
    sbat=re.findall(rb'\nboot,1,Infiltrator-Projects,boot,([^,]+),https://github.com/Infiltrator-Projects/Boot\r?\n',path.read_bytes())
    assert len(sbat)==1,sbat
    installed['infiltrator-boot']=sbat[0].decode()
    print('Signed BOOT SBAT release',installed['infiltrator-boot'])
    print(output('dpkg-query','-W','mintupdate','infiltratoros'))
    lines=output('sudo','-Hu','oscheck','env','DISPLAY=:0','APT_CONFIG='+str(work/'installed.conf'),'LC_ALL=C','mintupdate-cli','list',cwd='/')
    Path("mint-list").write_text(lines)
    updates={l.split()[1] for l in lines.splitlines() if len(l.split())>=3}
    print("Selected components offered by Mint",sorted(set(expected)&updates))
    simulated=output('apt-get','-s','upgrade',env=dict(os.environ,APT_CONFIG=str(work/'installed.conf')))
    Path('apt-simulation').write_text(simulated)
    updates.update(re.findall(r'^Inst (\S+)',simulated,re.M))

good=0
same=0
with Path("audit.tsv").open('w') as out:
    for pkg,(repo,version,filename,sha) in expected.items():
        row=[pkg,repo,version,bare.get(pkg,'absent'),results[pkg],installed.get(pkg,''),candidates.get(pkg,''),built.get(pkg,''),'update' if pkg in updates else '-']
        print(*row,sep='\t',file=out)
        match=results[pkg]=='verified'
        good+=match
        if guest: match=match and installed.get(pkg)==version and pkg not in updates and candidates.get(pkg)==version
        same+=match
        if not match: print('CHECK',*row)
print('VERIFIED',good,'of 104 beta entries')
if guest: print('IDENTICAL',same,'of 104 versions')
if '--require-equal' in sys.argv and same!=104:
    raise SystemExit('Version check failed')

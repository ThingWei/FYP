"""Validate exported evidence, source preservation and secret exclusion."""
from pathlib import Path
import hashlib,html,json,re
from PIL import Image
ROOT=Path(__file__).resolve().parents[2];OUT=ROOT/'FYP_Report_Evidence'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(p):return json.loads(p.read_text(encoding='utf-8-sig'))
checks=[]
baseline=load(OUT/'_audit/tracked_baseline.json')
changed=[name for name,digest in baseline.items() if not (ROOT/name).is_file() or sha(ROOT/name)!=digest]
assert not changed,'Tracked application files changed; inspect privately.'
checks.append({'check':'Tracked repository files unchanged','files':len(baseline),'passed':True})
code=load(OUT/'source_code_manifest.json')
for r in code:
 p=ROOT/r['file'];assert sha(p)==r['sourceSha256']
 actual='\n'.join(p.read_text(encoding='utf-8-sig').splitlines()[r['start']-1:r['end']])+'\n'
 assert actual==(OUT/r['codeText']).read_text(encoding='utf-8')
 assert hashlib.sha256(actual.encode()).hexdigest()==r['excerptSha256']
 with Image.open(OUT/r['png']) as im:
  assert im.width==2000 and min(im.info['dpi'])>=299
checks.append({'check':'Code text, source line ranges, file hashes and PNGs match','figures':len(code),'passed':True})
body=(OUT/'START_HERE.html').read_text(encoding='utf-8')
links=[]
for raw in re.findall(r'(?:href|src)="([^"]+)"',body):
 link=html.unescape(raw)
 if link.startswith('#'):continue
 assert not re.match(r'^(https?|file):',link),'Unexpected network/absolute link'
 p=(OUT/link).resolve();assert p.is_relative_to(OUT.resolve()) and p.is_file(),link
 links.append(link)
checks.append({'check':'Offline HTML images and links resolve within pack','links':len(links),'passed':True})
for p in (OUT/'Chapter_6/Attribute_CNN').glob('*_metadata.json'):
 m=load(p);cm=m['evaluation']['object']['confusionMatrix'];n=sum(map(sum,cm))
 assert n==m['evaluation']['object']['samples']
 accuracy=sum(row[i] for i,row in enumerate(cm))/n
 assert abs(accuracy-m['evaluation']['object']['accuracy'])<1e-10
 assert m['weightsMatchMetadata']
checks.append({'check':'Recorded object accuracies agree with full confusion matrices; weight fingerprints match','passed':True})
risk=load(OUT/'Chapter_6/Photo_Risk_CNN/candidate_metrics.json');cm=risk['testMetrics']['confusionMatrix']
assert sum(map(sum,cm))==risk['testMetrics']['samples']
assert abs(sum(row[i] for i,row in enumerate(cm))/risk['testMetrics']['samples']-risk['testMetrics']['accuracy'])<1e-10
checks.append({'check':'Recorded photo-risk accuracy agrees with confusion matrix','passed':True})
# Exact-match audit uses private values only in memory. Never print or export them.
secret_values=[]
for relative in ['services/api/.env','services/ai/.env']:
 for line in (ROOT/relative).read_text(encoding='utf-8-sig').splitlines():
  if '=' not in line or line.lstrip().startswith('#'):continue
  key,value=line.split('=',1);value=value.strip().strip('\"\'')
  if re.search(r'KEY|TOKEN|PASSWORD|SECRET|MONGODB_URI',key,re.I) and len(value)>=12:
   secret_values.append(value)
text_files=[p for p in OUT.rglob('*') if p.is_file() and p.suffix in ['.txt','.json','.html','.csv','.py']]
for p in text_files:
 s=p.read_text(encoding='utf-8-sig',errors='replace')
 assert not any(value in s for value in secret_values),'Private setting found in pack; inspect privately.'
 assert not re.search(r'-----BEGIN (?:RSA |EC )?PRIVATE KEY-----',s),'Private key material found'
checks.append({'check':'No exact private key/token/password/database-URI values exported','filesChecked':len(text_files),'passed':True})
test_evidence=load(OUT/'Chapter_6/Automated_Testing/existing_test_evidence.json')
assert all(r['recordedSummaryLines'] for r in test_evidence)
assert all(not r['newExecution'] for r in test_evidence)
assert load(OUT/'Chapter_6/Manual_Testing/manual_case_status_counts.json')['counts']=={'Not run':584}
checks.append({'check':'Historical test summaries have source lines; manual cases not promoted to passes','passed':True})
result={'verifiedDateMYT':'2026-12-04','allPassed':True,'checks':checks,'newApplicationTestRuns':0,
 'newManualTestPasses':0,'applicationModified':False,'modelTrainingPerformed':False,
 'runtimeScreenshotsCapturedInThisTask':False,'pngCount':len(list(OUT.glob('Chapter_*/*/*.png')))}
(OUT/'PACK_VERIFICATION.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result))

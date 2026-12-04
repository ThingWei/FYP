"""Read-only repository inspection. Writes only inside FYP_Report_Evidence."""
from pathlib import Path
import collections, csv, hashlib, importlib.metadata, json, platform, re, subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'FYP_Report_Evidence'
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def read(p):
    b = p.read_bytes()
    return b.decode('utf-16') if b.startswith((b'\xff\xfe', b'\xfe\xff')) else b.decode('utf-8-sig', errors='replace')
def load(p): return json.loads(read(p))
def save(name, obj):
    p = OUT / name; p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(obj, indent=2, ensure_ascii=False), encoding='utf-8')
def table(name, rows):
    p = OUT / name; p.parent.mkdir(parents=True, exist_ok=True)
    with p.open('w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)

tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
baseline_file = OUT / '_audit' / 'tracked_baseline.json'
if not baseline_file.exists():
    save('_audit/tracked_baseline.json', {s:sha(ROOT/s) for s in tracked if s and (ROOT/s).is_file()})
save('_audit/repository.json', {'commit':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT).decode().strip(),
    'subject':subprocess.check_output(['git','log','-1','--format=%s'],cwd=ROOT).decode().strip(),
    'collectedDateMYT':'2026-12-04', 'worktreeStatus':subprocess.check_output(['git','status','--short'],cwd=ROOT).decode(),
    'chapterMapping':'5 Implementation; 6 Testing and results; 7 Discussion and limitations. Adapt headings to institutional template.',
    'noNewApplicationTestsRun':True})

packages = {}
for name in ['torch','torchvision','transformers','ultralytics','numpy','Pillow','matplotlib','Pygments','fastapi','uvicorn','opencv-python','scikit-learn','pytest']:
    try: packages[name] = importlib.metadata.version(name)
    except importlib.metadata.PackageNotFoundError: packages[name] = 'not installed in inspected AI environment'
import torch
packages.update(Python=platform.python_version(), torchCudaBuild=torch.version.cuda,
    torchCudaAvailable=torch.cuda.is_available(), torchRuntimeThreads=torch.get_num_threads(),torchRuntimeVersion=torch.__version__)
node = {}
for folder, names in [('services/api',['express','mongoose','ethers','@supabase/supabase-js','firebase-admin','socket.io']),('blockchain',['hardhat'])]:
    for n in names:
        p=ROOT/folder/'node_modules'/n/'package.json'
        node[n]=load(p).get('version') if p.exists() else 'not present at inspected node_modules path'
save('_audit/software-python-node.json', {'pythonEnvironment':packages,'installedNodePackages':node,
    'note':'Installed versions inspected now; historical logs do not prove this was the exact environment used for every previous run.'})
safe_configuration=[]
for relative,allowed in [('services/ai/.env',{'ITEM_ATTRIBUTE_MODEL_DIR','ITEM_DESCRIPTION_ENABLED','ITEM_DESCRIPTION_MODEL_DIR','IMAGE_RISK_MODEL_PATH'}),('services/api/.env',{'STORAGE_PROVIDER','STORAGE_MODE','PORT'})]:
    for number,line in enumerate(read(ROOT/relative).splitlines(),1):
        if '=' in line and line.split('=',1)[0].strip() in allowed:
            key,value=line.split('=',1);safe_configuration.append({'file':relative,'line':number,'setting':key.strip(),'value':value.strip()})
save('_audit/safe_configuration.json',{'allowlistedSettings':safe_configuration,'note':'Only non-secret model/provider selectors exported; this is file configuration, not proof that a running process loaded it.'})
attribute_selector=next((r['value'].strip('\"\'') for r in safe_configuration if r['setting']=='ITEM_ATTRIBUTE_MODEL_DIR'),'models/item_attributes')
configured_attribute_path=(ROOT/'services/ai'/attribute_selector).resolve()

models=[]; class_rows=[]; metric_rows=[]; head_rows=[]; histories={}; datasets=[]
for name in ['item-object-cpu-v1','item-characteristics-cpu-v1','item-appearance-cpu-v2']:
    directory=ROOT/'services/ai/.data/candidates'/name
    m=load(directory/'metadata.json'); coverage=load(directory/'coverage.json'); prep=load(directory/'preparation.json')
    h=load(directory/'history.json'); histories[name]=h
    safe={k:m[k] for k in ['contract','architecture','preprocessing','version','labelVersion','labels','supportedTypes','supportedAttributes','weightsSha256','evaluation','datasetFingerprint','seed','threshold','initialization','initializationCandidate','fineTunedBackbone','cachedFrozenFeatures','frozenObjectHead','objectSupportSource','trainingConfiguration'] if k in m}
    safe['inspectedWeightsSha256']=sha(directory/'weights.pt');safe['weightsMatchMetadata']=safe['inspectedWeightsSha256']==m['weightsSha256']
    save(f'Chapter_6/Attribute_CNN/{name}_metadata.json',safe)
    save(f'Chapter_6/Attribute_CNN/{name}_history.json',h)
    save(f'Chapter_6/Attribute_CNN/{name}_validation.json',load(directory/'validation.json'))
    if (directory/'deployment-review.json').exists(): save(f'Chapter_6/Attribute_CNN/{name}_support_review.json',load(directory/'deployment-review.json'))
    model={k:safe[k] for k in ['version','supportedTypes','supportedAttributes','weightsMatchMetadata','trainingConfiguration']}
    model.update(candidate=name,configuredInPrivateEnvironment=directory.resolve()==configured_attribute_path,metadataPath=(directory/'metadata.json').relative_to(ROOT).as_posix(),
       metadataSha256=sha(directory/'metadata.json'),evaluationScope=m['evaluation'].get('kind'),realRentalPhotoEvaluation=m['evaluation'].get('realRentalPhotoEvaluation'),
       physicalItemIndependenceVerified=m['evaluation'].get('physicalItemIndependenceVerified'),initialization=m.get('initialization'),fineTunedBackbone=m.get('fineTunedBackbone'),frozenObjectHead=m.get('frozenObjectHead',False),
       configuredLabelCounts={k:len(v) for k,v in m['labels'].items()},epochsRecorded=len(h),testObject=m['evaluation']['object'])
    # Summary keeps scalar metrics; full matrix/per-class values are separate exports.
    model['testObject']={k:v for k,v in model['testObject'].items() if k not in ['confusionMatrix','perClass']}
    models.append(model)
    for head, labels in m['labels'].items():
        for label in labels:
            class_rows.append({'candidate':name,'head':head,'label':label,'enabledForInference':label in (m['supportedTypes'] if head=='object' else m['supportedAttributes'].get(head,[]))})
    for label, counts in coverage['perType'].items():
        metric=m['evaluation']['object']['perClass'].get(label,{})
        metric_rows.append({'candidate':name,'object':label,**counts,**{k:metric.get(k) for k in ['samples','precision','recall','f1']},'enabledForInference':label in m['supportedTypes']})
    for head in ['colour','shape','element']:
        for label, metric in m['evaluation'][head]['perAttribute'].items():
            head_rows.append({'candidate':name,'head':head,'label':label,**{k:metric.get(k) for k in ['samples','positiveSamples','negativeSamples','precision','recall','f1']},'enabledForInference':label in m['supportedAttributes'][head]})
    manifest=directory/'dataset-manifest.jsonl'
    if name=='item-object-cpu-v1':manifest=ROOT/'services/ai/.data/datasets/downloaded-items-v1/cpu-object-reviewed-v1/manifest.jsonl'
    stats={'candidate':name,'preparationSource':(directory/'preparation.json').relative_to(ROOT).as_posix(),'preparationSha256':sha(directory/'preparation.json')}
    if manifest.exists():
        rows=[json.loads(s) for s in read(manifest).splitlines() if s.strip()]
        stats.update(manifestPath=manifest.relative_to(ROOT).as_posix(),manifestSha256=sha(manifest),rows=len(rows),
            splitRows=dict(collections.Counter(r['split'] for r in rows)),sourceRows=dict(collections.Counter(r.get('source','unknown') for r in rows)),
            uniqueImagePaths=len({r['path'] for r in rows}),sourceGroupCount=len({r['item_id'] for r in rows}),
            labelReviewStatus=dict(collections.Counter(r.get('review_status','unknown') for r in rows)))
        groups={s:{r['item_id'] for r in rows if r['split']==s} for s in ['train','validation','test']}
        stats['sourceGroupOverlap']={f'{a}_{b}':len(groups[a]&groups[b]) for a,b in [('train','validation'),('train','test'),('validation','test')]}
    stats['preparationNotes']={k:v for k,v in prep.items() if k in ['rows','imageFiles','splitPolicy','heads','evaluationScope','reviewScope','physicalItemIndependenceVerified','allImagesIndividuallyReviewed','counts','newHumanTestImagesUsed','testReuse','splitsPreserved','annotatedRows','reviewedCrops','images','status']}
    datasets.append(stats)
table('Chapter_6/Attribute_CNN/supported_classes.csv',class_rows)
table('Chapter_6/Attribute_CNN/object_class_counts_and_metrics.csv',metric_rows)
table('Chapter_6/Attribute_CNN/attribute_metrics.csv',head_rows)
save('Chapter_6/Attribute_CNN/model_summary.json',models)
save('Chapter_6/Datasets/dataset_statistics.json',datasets)

riskdir=ROOT/'services/ai/.data/candidates/item-risk-public-round1'
risk=load(riskdir/'image_risk_metrics.json');save('Chapter_6/Photo_Risk_CNN/candidate_metrics.json',risk)
save('Chapter_6/Photo_Risk_CNN/training_configuration.json',load(riskdir/'configuration.json'))
extra={'metadata.json':''}
riskpath=ROOT/'services/ai/models/image_risk_efficientnet.pt'
torch.jit.load(str(riskpath),map_location='cpu',_extra_files=extra)
embedded=json.loads(extra['metadata.json']);save('Chapter_6/Photo_Risk_CNN/deployed_embedded_metadata.json',embedded)
candidates=[{'path':p.relative_to(ROOT).as_posix(),'sha256':sha(p)} for p in riskdir.glob('*.pt')]
save('Chapter_6/Photo_Risk_CNN/artifact_verification.json',{'deployedPath':riskpath.relative_to(ROOT).as_posix(),'deployedSha256':sha(riskpath),
    'candidateArtifacts':candidates,'candidateHashMatch':any(p['sha256']==sha(riskpath) for p in candidates),
    'note':'Candidate report deployed=false describes export-time state. Current deployed artifact inspected independently; embedded metadata is authoritative for its contents.'})

tests=[]
paths=[ROOT/'.data/testing/20261130-173321-2743b714/api.log',ROOT/'.data/testing/local-storage-flutter-full.log',ROOT/'.data/testing/local-storage-flutter-analysis.log',
    ROOT/'.data/testing/local-storage-android-build.log',ROOT/'.data/testing/local-storage-main-web-build.log',ROOT/'.data/testing/local-storage-admin-build.log',
    ROOT/'.data/testing/item-description-ai-full.log',ROOT/'.data/testing/item-characteristics-v2/ai-full-final.log',*sorted((ROOT/'.data/testing').glob('local-storage*ps1.log')),ROOT/'.data/testing/local-storage-launcher.log',ROOT/'.data/testing/local-storage-terminal.log']
for p in paths:
    if not p.exists():continue
    lines=read(p).splitlines();matches=[]
    if p.name=='api.log':matches=[(i,l) for i,l in enumerate(lines,1) if re.match(r'^[#\u2139]\s+(tests|suites|pass|fail|cancelled|skipped|todo|duration_ms)\b',l)]
    elif 'ai-full' in p.name:matches=[(i,l) for i,l in enumerate(lines,1) if re.search(r'\d+ passed|\d+ failed',l)]
    elif 'flutter-full' in p.name:matches=[(i,l) for i,l in enumerate(lines,1) if 'All tests passed!' in l or 'Some tests failed' in l]
    elif 'analysis' in p.name:matches=[(i,l) for i,l in enumerate(lines,1) if 'No issues found!' in l or re.search(r'\d+ issues found',l)]
    elif 'build' in p.name:matches=[(i,l) for i,l in enumerate(lines,1) if 'Built ' in l or 'Build process failed' in l]
    else:matches=[(i,l) for i,l in enumerate(lines,1) if 'PASS:' in l or 'Passed:' in l or 'passed' in l.lower()][-3:]
    # Do not copy entire logs, user paths, request data or fixture credentials.
    safe=[{'line':i,'text':re.sub(r'[A-Z]:[/\\]Users[/\\][^/\\\s]+[/\\]FYP','<REPOSITORY>',l)} for i,l in matches]
    tests.append({'source':p.relative_to(ROOT).as_posix(),'sourceSha256':sha(p),'recordedSummaryLines':safe,
        'fileModifiedUTC':__import__('datetime').datetime.fromtimestamp(p.stat().st_mtime,__import__('datetime').timezone.utc).isoformat(),'newExecution':False})
save('Chapter_6/Automated_Testing/existing_test_evidence.json',tests)
save('Chapter_6/Automated_Testing/api_run_summary.json',load(ROOT/'.data/testing/20261130-173321-2743b714/automated-results.json'))
device=load(ROOT/'.data/testing/local-storage-device-result.json');device.pop('device',None)
save('Chapter_6/Manual_Testing/existing_storage_walkthrough.json',{'source':'.data/testing/local-storage-device-result.json','sourceSha256':sha(ROOT/'.data/testing/local-storage-device-result.json'),'recordedResult':device,'observedInThisEvidenceTask':False})
save('Chapter_6/Manual_Testing/existing_private_upload_checks.json',load(ROOT/'.data/testing/local-storage-private-integration.json'))
manual=load(ROOT/'.data/testing/20261130-173321-2743b714/manual-results.json')
def statuses(v):
    if isinstance(v,dict):
        if 'status' in v and v['status'] in ['Pass','Fail','Blocked','Not run']: yield v['status']
        for x in v.values():yield from statuses(x)
    elif isinstance(v,list):
        for x in v:yield from statuses(x)
save('Chapter_6/Manual_Testing/manual_case_status_counts.json',{'source':'.data/testing/20261130-173321-2743b714/manual-results.json','counts':dict(collections.Counter(statuses(manual))),
    'note':'Prepared manual cases do not become passes because API or Flutter unit tests passed.'})
print(json.dumps({'attributeCandidates':len(models),'testSources':len(tests),'riskCandidateMatchesCurrentArtifact':any(p['sha256']==sha(riskpath) for p in candidates),
    'datasetSplits':[{k:d.get(k) for k in ['candidate','rows','splitRows']} for d in datasets]}))

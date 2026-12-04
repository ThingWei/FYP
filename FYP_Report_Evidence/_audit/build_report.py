"""Build report tables, measured-result plots and an offline evidence index."""
from pathlib import Path
import csv, html, json, os, re, textwrap
ROOT=Path(__file__).resolve().parents[2];OUT=ROOT/'FYP_Report_Evidence'
os.environ['MPLCONFIGDIR']=str(OUT/'_audit/matplotlib-cache')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np
from PIL import Image,ImageDraw,ImageFont

def get(name):return json.loads((OUT/name).read_text(encoding='utf-8-sig'))
def save(name,x):
 p=OUT/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(x,indent=2,ensure_ascii=False),encoding='utf-8')
def esc(x):return html.escape(str(x))
BLUE='#2563EB';INK='#0F172A';GRAY='#475569'
plt.rcParams.update({'font.size':12,'axes.spines.top':False,'axes.spines.right':False,'axes.labelcolor':INK,'text.color':INK,'figure.facecolor':'white','savefig.facecolor':'white'})
figs=[]
def record(path,caption,source,note=''):
 figs.append({'png':path,'caption':caption,'source':source,'note':note})
def chart(fig,path,caption,source,note=''):
 p=OUT/path;p.parent.mkdir(parents=True,exist_ok=True)
 fig.text(.03,.015,textwrap.fill(caption,145),fontsize=10,ha='left',va='bottom',color=GRAY)
 fig.savefig(p,dpi=200,bbox_inches='tight');plt.close(fig);record(path,caption,source,note)
font=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',28)
bold=ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf',30)
title=ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf',37)
def table_image(path,heading,headers,rows,widths,caption,source,note=''):
 W=sum(widths)+80;y=110;prepared=[]
 for row in [headers,*rows]:
  parts=[textwrap.wrap(str(v),max(10,int((w-34)/15.8)),break_long_words=True,break_on_hyphens=False) or [''] for v,w in zip(row,widths)]
  height=max(map(len,parts))*39+30;prepared.append((parts,height));y+=height
 caps=textwrap.wrap(caption,int((W-90)/14.5));H=y+len(caps)*38+64
 im=Image.new('RGB',(W,H),'white');d=ImageDraw.Draw(im);d.rectangle((0,0,W,12),fill=BLUE);d.text((40,32),heading,font=title,fill=INK);y=110
 for i,(parts,height) in enumerate(prepared):
  x=40
  for lines,w in zip(parts,widths):
   d.rectangle((x,y,x+w,y+height),fill='#DBEAFE' if i==0 else ('#F8FAFC' if i%2 else 'white'),outline='#CBD5E1',width=1)
   for j,line in enumerate(lines):d.text((x+16,y+13+j*39),line,font=bold if i==0 else font,fill=INK)
   x+=w
  y+=height
 y+=24
 for line in caps:d.text((40,y),line,font=font,fill=GRAY);y+=38
 p=OUT/path;p.parent.mkdir(parents=True,exist_ok=True);im.save(p,dpi=(300,300));record(path,caption,source,note)

models=get('Chapter_6/Attribute_CNN/model_summary.json');stats=get('Chapter_6/Datasets/dataset_statistics.json');risk=get('Chapter_6/Photo_Risk_CNN/candidate_metrics.json')
names={'item-object-cpu-v1':'Object v1','item-characteristics-cpu-v1':'Characteristics v1','item-appearance-cpu-v2':'Appearance v2 (configured)'}
for i,m in enumerate(models):
 name=m['candidate'];history=get(f'Chapter_6/Attribute_CNN/{name}_history.json');epochs=[r['epoch'] for r in history]
 fig,axes=plt.subplots(1,2,figsize=(12,4.6));fig.subplots_adjust(bottom=.24,top=.83,wspace=.3)
 fig.suptitle(names[name]+' — saved training history',fontweight='bold')
 for ax,field,lab in [(axes[0],'Loss','Multi-head loss'),(axes[1],'Accuracy','Object accuracy')]:
  ax.plot(epochs,[r['train'+field] for r in history],'-o',color=BLUE,label='Training',lw=2,ms=4)
  ax.plot(epochs,[r['validation'+field] for r in history],'-s',color='#D97706',label='Validation',lw=2,ms=4)
  ax.set(xlabel='Epoch',ylabel=lab,xticks=epochs);ax.grid(alpha=.18);ax.legend(fontsize=10)
 axes[1].set_ylim(0,1.05)
 chart(fig,f'Chapter_6/Attribute_CNN/{name}_training_curves.png',f'Figure 6.{5+i}. Recorded eight-epoch loss and object-accuracy history for {names[name]}; these curves do not measure authenticity.',f'services/ai/.data/candidates/{name}/history.json','Appearance v2 freezes the encoder and object head; its object-accuracy curve does not imply that object weights were retrained.')

for i,m in enumerate([models[0],models[-1]]):
 raw=get(f'Chapter_6/Attribute_CNN/{m["candidate"]}_metadata.json');cm=np.array(raw['evaluation']['object']['confusionMatrix']);labels=raw['labels']['object'];active=np.where(cm.sum(0)+cm.sum(1)>0)[0];reduced=cm[np.ix_(active,active)]
 fig,ax=plt.subplots(figsize=(10,8.8));fig.subplots_adjust(bottom=.28,left=.2,top=.91);image=ax.imshow(reduced,cmap='Blues');fig.colorbar(image,ax=ax,fraction=.04,pad=.025)
 ax.set(xticks=range(len(active)),yticks=range(len(active)),xticklabels=[labels[j].replace('_',' ') for j in active],yticklabels=[labels[j].replace('_',' ') for j in active],xlabel='Predicted class',ylabel='True class',title=f'{names[m["candidate"]]} — test confusion matrix (n={raw["evaluation"]["samples"]})')
 plt.setp(ax.get_xticklabels(),rotation=55,ha='right',fontsize=9);plt.setp(ax.get_yticklabels(),fontsize=9)
 for r in range(len(active)):
  for c in range(len(active)):
   if reduced[r,c]:ax.text(c,r,str(reduced[r,c]),ha='center',va='center',fontsize=10,color='white' if reduced[r,c]>reduced.max()/2 else INK)
 chart(fig,f'Chapter_6/Attribute_CNN/{m["candidate"]}_confusion_matrix.png',f'Figure 6.{8+i}. Observed test confusion matrix for {names[m["candidate"]]}; all-zero rows/columns omitted only from this visualization.',m['metadataPath'],'The full 83-class confusion matrix remains in the accompanying JSON. The 47-image appearance test is reused diagnostic data, not a fresh independent evaluation.')

fig,ax=plt.subplots(figsize=(6.8,5.8));fig.subplots_adjust(bottom=.25);cm=np.array(risk['testMetrics']['confusionMatrix']);im=ax.imshow(cm,cmap='Blues');ax.set(xticks=[0,1],yticks=[0,1],xticklabels=risk['classes'],yticklabels=risk['classes'],xlabel='Predicted class',ylabel='True class',title='Photo-risk CNN — labelled-manipulation test set')
for i in range(2):
 for j in range(2):ax.text(j,i,str(cm[i,j]),ha='center',va='center',fontsize=19,color='white' if cm[i,j]>cm.max()/2 else INK)
chart(fig,'Chapter_6/Photo_Risk_CNN/confusion_matrix.png','Figure 6.10. Binary photo-risk confusion matrix on 2,714 labelled manipulation examples; reviewed-real rental-photo performance is not evaluated.','services/ai/.data/candidates/item-risk-public-round1/image_risk_metrics.json')

table_image('Chapter_6/Datasets/dataset_summary.png','Training and evaluation cohorts',['Experiment','Training','Validation','Test','Interpretation'],[
 ['Object v1',1824,380,438,'Public source-group diagnostic'],['Characteristics v1',1823,379,438,'47 attribute-annotated diagnostic test images within the object cohort; not all 438 have known attributes'],['Appearance v2',929,184,47,'Agent-reviewed; reuses earlier 47-image diagnostic test'],['Photo-risk CNN',12883,2715,2714,'Labelled manipulation / synthetic-only scope']],
 [380,250,250,250,790],'Figure 6.11. Actual saved dataset row counts; rows/crops are not necessarily distinct physical objects.','Chapter_6/Datasets/dataset_statistics.json; Chapter_6/Photo_Risk_CNN/candidate_metrics.json')
table_image('Chapter_6/Attribute_CNN/measured_results.png','Recorded CNN test results',['Model / cohort','Samples','Accuracy','Macro F1','Scope'],[
 [names[m['candidate']],m['testObject']['samples'],f"{m['testObject']['accuracy']*100:.2f}%",f"{m['testObject']['f1']:.4f}",'Public diagnostic; no verified physical-item independence'] for m in models]+[
 ['Photo-risk CNN',2714,f"{risk['testMetrics']['accuracy']*100:.2f}%",f"{risk['testMetrics']['macroF1']:.4f}",'Labelled manipulation; synthetic-only scope']],
 [450,190,250,230,800],'Figure 6.12. Saved object-classification and photo-risk results on different cohorts; this is not a ranking or a common-holdout model comparison.','Exported candidate metadata and photo-risk metrics')
last=models[-1]
table_image('Chapter_6/Attribute_CNN/configured_support.png','Configured attribute CNN support',['Head','Output vocabulary','Enabled labels'],[
 ['Object',83,', '.join(last['supportedTypes'])],['Colour',14,'None'],['Shape',8,', '.join(last['supportedAttributes']['shape'])],['Visible element',37,', '.join(last['supportedAttributes']['element'])]],
 [350,400,1170],'Figure 6.13. Output dimensions and enabled inference labels of the configured appearance candidate; configured outputs are not full category coverage.','services/ai/.data/candidates/item-appearance-cpu-v2/metadata.json')

tests=get('Chapter_6/Automated_Testing/existing_test_evidence.json')
testrows=[['Express API','960 passed; 3 skipped; 0 failed','30 Nov 2026','Saved API run, 963 tests'],['Flutter','1,216 passed; 3 skipped','30 Nov 2026','Saved full Flutter log'],['Python AI','750 passed; 4 warnings','29 Nov 2026','Saved item-description-ai-full.log'],['Flutter analysis','No issues found','30 Nov 2026','Saved analysis output'],['Builds','Main Web, Admin Web, Android debug built','30 Nov 2026','Build success only, not manual acceptance'],['Manual plan','584 Not run','Prepared 30 Nov','No automatic/manual equivalence'],['Admin browser','User manual check pending','Existing storage note','No observed browser acceptance']]
table_image('Chapter_6/Automated_Testing/recorded_test_summary.png','Existing test and build evidence',['Layer','Recorded result','Recorded period','Limit'],testrows,[350,650,310,610],
 'Figure 6.14. Historical automated results and explicitly incomplete manual acceptance. No application tests were rerun while assembling this pack.','Chapter_6/Automated_Testing/existing_test_evidence.json; Chapter_6/Manual_Testing/manual_case_status_counts.json')

hw=get('_audit/hardware.json');sw=get('_audit/software-host.json');py=get('_audit/software-python-node.json')
cpu=hw['CPU'];system=hw['System'];nvidia=sw['NvidiaSmi'][0].split(', ')
hwrows=[['Inspection date','4 December 2026; current computer only'],['CPU',cpu['Name'].strip()],['CPU resources',f"{cpu['NumberOfCores']} cores / {cpu['NumberOfLogicalProcessors']} logical processors"],['Physical memory',f"{sum(r['Capacity'] for r in sw['PhysicalMemoryModules'])/2**30:.0f} GiB installed; {system['MemoryGiB']} GiB OS-visible"],['Discrete GPU',f'{nvidia[0]}; {nvidia[1]} MiB reported by nvidia-smi'],['NVIDIA driver',nvidia[2]],['Operating system',f"{hw['OS']['Caption']}; build {hw['OS']['BuildNumber']}; {hw['OS']['OSArchitecture']}"],['Primary fixed storage','Predator SSD GM9 2TB (1907.73 GiB); Kingston SFYRSK1000G (931.51 GiB)'],['Saved CNN training device','CPU; 4 Torch threads; 1 image-processing thread'],['Torch CUDA in inspected environment',f"available={py['pythonEnvironment']['torchCudaAvailable']}; compiled CUDA={py['pythonEnvironment']['torchCudaBuild']}"],['Historical hardware attribution','Saved training configurations do not identify the historical host. Do not claim these runs used the currently detected GPU.']]
table_image('Chapter_5/Environment/hardware_specifications.png','Inspected hardware and recorded training device',['Specification','Observed value'],hwrows,[560,1360],
 'Figure 5.41. Read-only hardware inspection on 4 December 2026, distinguished from the CPU settings stored in training artifacts.','_audit/hardware.json; _audit/software-host.json; candidate trainingConfiguration')
softrows=[['Flutter',sw['Flutter']['frameworkVersion']+' ('+sw['Flutter']['channel']+')'],['Dart',sw['Flutter']['dartSdkVersion']],['Python AI environment',py['pythonEnvironment']['Python']],['Node.js',sw['Node']],['PowerShell',hw['PowerShell']],['Java',sw['Java'][0]],['Git',sw['Git']]]+[[k,v] for k,v in py['pythonEnvironment'].items() if k in ['torch','torchvision','ultralytics','transformers','fastapi','uvicorn','numpy','Pillow','scikit-learn','opencv-python','pytest']]+[[k,v] for k,v in py['installedNodePackages'].items()]
for i in range(0,len(softrows),13):
 table_image(f'Chapter_5/Environment/software_versions_{i//13+1}.png','Inspected software versions',['Component','Installed version'],softrows[i:i+13],[660,1260],f'Figure 5.42{chr(97+i//13)}. Installed software versions inspected on 4 December 2026; these are not inferred from dependency version ranges.','_audit/software-host.json; _audit/software-python-node.json')

fig,ax=plt.subplots(figsize=(12,5));fig.subplots_adjust(bottom=.22);ax.axis('off')
def box(x,y,w,h,text,color='#EFF6FF'):
 ax.add_patch(plt.Rectangle((x,y),w,h,facecolor=color,edgecolor=BLUE,lw=1.5));ax.text(x+w/2,y+h/2,text,ha='center',va='center',fontsize=12)
box(.01,.38,.17,.25,'224 x 224\nRGB crop');box(.24,.38,.21,.25,'EfficientNet-B0\nfeatures');box(.51,.38,.18,.25,'Global pooling\n1,280 features')
for y,label in [(.79,'Object: 83'),(.55,'Colour: 14'),(.31,'Shape: 8'),(.07,'Element: 37')]:
 box(.78,y,.2,.15,label);ax.annotate('',xy=(.78,y+.075),xytext=(.69,.505),arrowprops={'arrowstyle':'->','color':GRAY})
for a,b in [(.18,.24),(.45,.51)]:ax.annotate('',xy=(b,.505),xytext=(a,.505),arrowprops={'arrowstyle':'->','color':GRAY})
ax.set(xlim=(0,1),ylim=(0,1),title='Implemented multi-head architecture — 4,189,450 parameters')
chart(fig,'Chapter_5/Attribute_CNN/architecture_diagram.png','Figure 5.40. Architecture derived from current AttributeCNN code and configured label dimensions; enabled labels are a smaller subset.','services/ai/app/services/item_attribute_model.py:10-22; Chapter_5/Attribute_CNN/architecture_counts.json','Source-derived explanatory diagram, not a runtime screenshot.')

table_image('Chapter_7/Model_Distinctions/model_responsibilities.png','Keep these evidence sources separate',['Component','Actual responsibility','Do not claim'],[
 ['Photo-risk EfficientNet-B0','Normal/risky photo-manipulation assistance','Authenticity, counterfeit, ownership or physical condition certification'],['Attribute EfficientNet-B0','Object identity plus supported colour/shape/element heads; Grad-CAM','All 83 objects or all 22 categories validated; current CNN colour support'],['YOLO / YOLO-World','Object classes, confidence and bounding boxes','CNN-trained part localization or proof that an item is genuine'],['Local Florence-2','Pretrained caption-derived visible descriptions','A colour description produced by the trained attribute CNN'],['Gemini fallback','Explicitly requested external assistance after unresolved local checks','Automatically enabled owner verification or a calibrated authenticity verdict']],
 [450,760,710],'Figure 7.1. Implementation-grounded responsibilities and limits of each image-assessment component.','Current Python services, API routing and Flutter display code')

save('result_figure_manifest.json',figs)

capture=[
 ('CAP-01','Owner','Open an owned physical listing with three permissioned photographs. Run Photo checks and wait for the saved result. Expand one Photo and Model evidence.','Capture the item, possible type and any warning. Record app build and date.','Local saved result, not proof of authenticity.'),
 ('CAP-02','Owner/Admin','Expand Model evidence for one photo with a detector result. Open the detected-item image in the existing viewer.','Capture actual class label and bounding rectangle with enough of the photo visible.','A YOLO bounding box is separate from the CNN Grad-CAM.'),
 ('CAP-03','Owner/Admin','In the same saved photo evidence, open CNN input and Model highlights. If no heatmap is returned, record unavailable rather than creating one.','Capture the input crop and corresponding class-specific heatmap together.','Grad-CAM is on the crop; it is not a segmentation mask or a part bounding box.'),
 ('CAP-04','Owner/Admin','Open Visible characteristics and the model evidence on a supported item. Record whether the displayed traits come from attributeCnn or visibleDescription in a private diagnostic view.','Show actual colour, shape and parts, including Not identified states.','Configured CNN colour labels are empty; captions can supply colour descriptions.'),
 ('CAP-05','Admin','Open a listing whose local routing says fallbackRequired=false, if one exists.','Capture the absence of the Gemini action alongside the completed local evidence.','If no qualifying real case exists, mark Blocked; an automated fixture is not a live screenshot.'),
 ('CAP-06','Admin','Open an uncertain listing. Capture Use Gemini before choosing it. Choose it only if authorized to forward these photos; wait for a real provider result.','Capture before, loading and actual returned findings or quota/unavailable state.','Do not expose the key, credit a fabricated response or describe a quota error as a pass.'),
 ('CAP-07','Android','Use the normal launcher with USB forwarding and local storage. Upload a harmless item photo through the app, save/reopen and enlarge it.','Capture the actual Android listing and local image.','No identity documents, exact private addresses, credentials or phone identifiers.'),
 ('CAP-08','Admin Web','Using the same local API, upload a harmless permitted evidence image where supported; reopen the record and enlarge it.','Capture successful Web upload and retrieval, or record failure.','Earlier storage note says user browser check pending; not passed by API CORS tests.'),
 ('CAP-09','Android/Admin','In local mode, open a record with an unavailable old Supabase photo.','Capture a stable placeholder and retained record details.','Do not delete or relabel old storage references to force a success.'),
 ('CAP-10','Terminal','Run the usual PowerShell launcher. Capture only non-secret readiness and forwarding lines.','Show API ready, AI ready, chain ID 1337 and Android forwarding.','Crop public IPs, account names, paths containing personal details and any secrets.'),
 ('CAP-11','Terminal','For fresh test evidence use the existing isolated test runner described in docs/testing/README.md; inspect the exact command first.','Capture dated terminal summaries and preserve complete private logs.','Never run tests against the shared live database or count prepared manual cases as passes.'),
 ('CAP-12','Supervisor walkthrough','Use separate owned accounts for booking, Owner approval, Owner handover, renter receipt, return and Owner completion.','Capture each actual status in order and record who acted.','Prepared completed history is not evidence that this manual flow was executed.')]
p=OUT/'Chapter_6/Manual_Testing/CAPTURE_CHECKLIST.csv';p.parent.mkdir(parents=True,exist_ok=True)
with p.open('w',encoding='utf-8-sig',newline='') as f:
 w=csv.writer(f);w.writerow(['ID','Actor','Steps','Capture','Interpretation','Result','Evidence file','Date / build','Notes'])
 for r in capture:w.writerow([*r,'Not run','','',''])

repo=get('_audit/repository.json');code=get('source_code_manifest.json')
css='''body{font:16px/1.65 system-ui,sans-serif;color:#0f172a;background:#f8fafc;margin:0}main{max-width:1180px;margin:auto;padding:30px}h1{font-size:32px}h2{margin-top:42px;border-bottom:2px solid #dbeafe;padding-bottom:8px}h3{font-size:20px}a{color:#1d4ed8}nav{display:flex;gap:20px;flex-wrap:wrap}section,.card,figure{background:#fff;padding:24px;margin:20px 0;border:1px solid #e2e8f0;border-radius:10px}figure img{display:block;max-width:100%;height:auto;margin:auto}figcaption{font-weight:600;margin-top:15px}small,.muted{color:#475569}table{border-collapse:collapse;width:100%;font-size:14px}th,td{border:1px solid #cbd5e1;text-align:left;vertical-align:top;padding:10px}th{background:#eff6ff}pre{white-space:pre-wrap;word-break:break-word;background:#f1f5f9;padding:14px;font:13px/1.55 Consolas,monospace}code{font-family:Consolas,monospace}input{padding:12px;width:min(95%,700px);font:inherit;border:1px solid #94a3b8;border-radius:6px}.note{border-left:4px solid #2563eb;padding:12px 18px;background:#eff6ff}.warning{border-left:4px solid #d97706;padding:12px 18px;background:#fffbeb}details{margin-top:10px}@media print{body{background:#fff}main{max-width:none;padding:0}figure{break-inside:avoid;padding:5px}nav,input{display:none}section{border:0}img{max-height:235mm}pre{font-size:9px}}'''
parts=[f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>RentHub FYP Evidence</title><style>{css}</style><main>',
 '<h1>RentHub — Chapters 5, 6 and 7 evidence</h1>',f'<p>Repository snapshot: <b>{esc(repo["commit"][:12])}</b> · inspected 4 December 2026. All results are attributed to saved files. No application source, models, environment configuration or database records were changed.</p>',
 '<nav><a href="#chapter5">Implementation</a><a href="#chapter6">Testing and results</a><a href="#chapter7">Discussion</a><a href="#captures">Capture instructions</a><a href="#source">Code figures</a><a href="SOURCE_CODE_INDEX.csv">CSV source index</a><a href="source_code_manifest.json">Code manifest</a><a href="_audit/safe_configuration.json">Non-secret configured selectors</a></nav>',
 '<p class="note">Working chapter mapping: <b>5 — Implementation; 6 — Testing and results; 7 — Discussion and limitations</b>. Rename these headings if your university template differs. PNG figures are in chapter/technology folders; matching TXT files contain the exact source excerpt. A &gt; gutter marker only wraps a long source line.</p>',
 '<p class="warning"><b>Key finding:</b> the configured attribute CNN has 83 object outputs but 12 enabled object types, no enabled colour labels, three enabled shapes and one enabled element. A separate pretrained Florence-2 caption model can supply visible descriptions. It must not be presented as the trained CNN.</p>',
 '<h2 id="chapter5">Chapter 5 — implementation evidence</h2>',
 '<section><h3>Two different CNNs</h3><p>The original photo-risk CNN is an EfficientNet-B0 binary classifier with <code>normal</code> and <code>risky</code> outputs. It provides photo-manipulation assistance. The newer <code>AttributeCNN</code> shares an EfficientNet-B0 feature extractor and a 1,280-dimensional pooled feature vector across four linear heads: object (83), colour (14), shape (8) and visible element (37). The current architecture contains 4,189,450 parameters. Saved experiments use CPU training with a frozen backbone; the configured appearance candidate also freezes its inherited object head. Therefore these runs should be described as transfer learning and head training, not training all convolutional weights from scratch.</p>',
 '<p>The training pipeline uses object cross-entropy and masked binary cross-entropy for known attributes. Unknown and obscured annotations do not become negatives. Validation loss selects the checkpoint. Weights, configuration, dataset fingerprint and evaluation evidence are exported into a candidate directory; deployment is a separate operation. Figures 5.1–5.9 provide the relevant implementation excerpts.</p>',
 '<h3>Localization, explanation and fallback</h3><p>YOLO produces object class scores and normalized bounding boxes, including coordinate recovery for rotated inputs. The CNN takes the highest-confidence detector crop, not a crop selected to force the requested listing category. Approximate GrabCut foreground extraction and ImageNet RGB normalization are shared with training. Grad-CAM uses gradients of a selected head logit with respect to the final feature map; the displayed heatmap is an explanation on the crop, not item-part segmentation.</p>',
 '<p>Local routing considers model agreement, confidence, image context, quality and availability. Uncertain evidence remains reviewable. The API binds results to upload hashes, product context and model signatures. Gemini requires an unresolved fallback condition and an explicit administrator request; it is neither an automatic owner authenticity verdict nor evidence that all categories are supported. The local Florence-2 path is separate caption generation; the Flutter appearance panel may prefer those traits over CNN outputs.</p>',
 '<h3>Storage and startup</h3><p>Temporary local storage writes to the persistent configured upload directory while preserving each upload’s provider and stable reference. Express serves protected bytes through the existing authenticated API connection, and private evidence keeps owner/admin/participant checks. Local mode pauses cloud reads and Flutter avoids forwarding session credentials to external image URLs. Android uses ADB reverse forwarding to the same API; Windows file paths are not image URLs.</p>',
 '<p>The PowerShell launcher supervises service readiness, provider compatibility and selected-device forwarding, with separate services-only operation and owned-process cleanup. Docker Compose is included only as declared configuration evidence: it does not currently mount persistent API uploads or the selected attribute-candidate directory. No container or cloud deployment was validated in this task.</p></section>',
 '<h2 id="chapter6">Chapter 6 — measured results and testing evidence</h2>',
 '<section><h3>Dataset and experiment boundaries</h3><p>The object experiment has 2,642 rows (1,824 training, 380 validation, 438 test) from public electronics/fashion sources. Rows include object crops and do not establish that every row represents a unique physical item. The characteristics experiment has 2,640 rows. The configured appearance experiment has 1,160 rows (929/184/47), with zero new human test images; preparation records explicitly state that the 47 diagnostic test images were reused. Source-group overlap checks are not proof of physical-item independence.</p>',
 '<p>Object v1 records 91.78% object accuracy and 0.8612 macro-F1 on 438 test rows. Characteristics v1 records 92.24% and 0.9004 on its 438-row object test cohort. Appearance v2 records 85.11% and 0.8349 on a different, reused 47-row diagnostic cohort. These are not common-holdout comparisons. Current inference support comes from saved support metadata, not merely from output-layer dimensions. Colour support is empty even though colour diagnostic scores exist. Full per-class counts, supported labels, validation results and confusion matrices accompany the PNG summaries.</p>',
 '<p>The photo-risk candidate uses CASIA2/AutoSplice-labelled manipulation data and is explicitly reported under a synthetic-only evaluation scope. Its test result is 68.64% accuracy and 0.6848 macro-F1 across 2,714 rows. The reviewed-real cohort has zero samples and is “not evaluated”. The currently deployed photo-risk artifact matches the candidate SHA-256, resolving the export-time report’s <code>deployed=false</code> flag without rewriting it. Neither CNN result proves real-listing authenticity, counterfeit detection or ownership.</p>',
 '<h3>Existing automated results</h3><p>Saved logs report 960 API tests passed, 3 skipped and 0 failed; 1,216 Flutter tests passed with 3 skipped; 750 Python AI tests passed with 4 warnings. Saved logs also show clean Flutter analysis and successful main/admin Web and Android debug builds. Each selected summary has its original file, exact log line and SHA-256 in <a href="Chapter_6/Automated_Testing/existing_test_evidence.json">the evidence ledger</a>. These are historical results, not fresh test executions or proof that all manual workflows passed.</p>',
 '<p>The prepared full-platform manual results contain 584 cases marked Not run. A separate saved Android local-storage walkthrough records upload, reopen, full-screen viewing and persistence after restart; its administrator-browser check remains pending. Automated API/CORS checks do not replace that browser walkthrough. Older failed runs may remain in the repository; this pack identifies the particular successful saved runs rather than claiming every historical execution succeeded.</p></section>',
 '<h2 id="chapter7">Chapter 7 — defensible discussion and limitations</h2>',
 '<section><p>The implementation combines complementary forms of evidence: YOLO localization, attribute-CNN predictions, binary photo-risk assistance, class-specific heatmaps and optional description/fallback services. This separation supports administrator review while preserving uncertainty. It does not justify calling the complete system an authenticity classifier.</p>',
 '<p>The principal limitations are limited supported object classes, weak or disabled colour prediction, reused/agent-reviewed diagnostic annotations, unverified physical-item independence and missing reviewed real-rental evaluation. Future work should collect permissioned, independently reviewed physical-item images, split by actual item identity, annotate visible and absent attributes, freeze an unseen evaluation set and report performance separately for each head and category. The 47-image reused diagnostic set must not be rebranded as an independent final benchmark.</p>',
 '<p>Grad-CAM offers an explanation of a selected network response; it is not a causal guarantee, detector box, damage measurement or proof of the predicted component. Caption-model and Gemini observations must retain their own provenance and should be evaluated independently. A demonstration with prepared listings or generated completion histories establishes interface behaviour only, not achieved-rental pricing accuracy or genuine marketplace activity.</p>',
 '<p>Local storage addresses the immediate cloud-egress problem but remains laptop-dependent: Atlas shares records, not local image files. Backups must pair upload records with their files. A second device needs those files or restored remote storage. Readiness and USB forwarding require running services; no uninterrupted network handover or hosted availability is claimed. Docker volume/candidate mounting and current dependency provisioning need separate deployment verification.</p>',
 '<p>Current hardware was inspected directly, including a Ryzen 9 7900, 32 GiB physical RAM and an RTX 5060 Ti reported at 16,311 MiB. Saved training configurations specify CPU, not GPU. Current hardware inspection cannot retroactively identify which machine performed earlier runs. Successful unit tests/builds should be discussed separately from pending manual acceptance, provider behaviour and independent AI validation.</p></section>',
 '<h2>Result figures and specifications</h2>']
for f in figs:
 parts.append(f'<figure><a href="{esc(f["png"])}"><img loading="lazy" src="{esc(f["png"])}" alt="{esc(f["caption"])}"></a><figcaption>{esc(f["caption"])}</figcaption><small>Source: {esc(f["source"])}</small>{f"<p class=note>{esc(f[chr(110)+chr(111)+chr(116)+chr(101)])}</p>" if f["note"] else ""}</figure>')
parts.append('<h2 id="captures">Actual runtime and manual capture instructions</h2><p>No new app screenshots or manual passes were created for this pack. Fill <a href="Chapter_6/Manual_Testing/CAPTURE_CHECKLIST.csv">CAPTURE_CHECKLIST.csv</a> only after observing the behaviour. Use harmless item photos. Do not include identity documents, exact private addresses, account tokens or credentials.</p>')
for cid,actor,steps,capture_text,limit in capture:
 parts.append(f'<section><h3>{esc(cid)} — {esc(actor)}</h3><p>{esc(steps)}</p><p><b>Capture:</b> {esc(capture_text)}</p><p class="note">{esc(limit)}</p><p>Result: Not run · Evidence file: __________ · Date/build: __________</p></section>')
parts.extend(['<h2 id="source">Source code figure index</h2>','<p>Paths and line numbers refer to the inspected snapshot. PNGs are 2,000 pixels wide, tagged at 300 DPI, and can be inserted directly into the report. Every figure has an exact TXT excerpt; code is not replaced by pseudocode.</p><input id="search" aria-label="Filter code evidence" placeholder="Filter by technology, function or file path">'])
for c in code:
 raw=(OUT/c['codeText']).read_text(encoding='utf-8')
 note_html='<p class=note>'+esc(c['note'])+'</p>' if c['note'] else ''
 parts.append(f'<figure class="codefigure" data-search="{esc((c["technology"]+" "+c["function"]+" "+c["file"]).lower())}"><h3>{esc(c["figure"])} — {esc(c["title"])}</h3><p><code>{esc(c["file"])}</code><br>Function: <b>{esc(c["function"])}</b> · exact lines <b>{c["start"]}–{c["end"]}</b></p><a href="{esc(c["png"])}"><img loading="lazy" src="{esc(c["png"])}" alt="{esc(c["caption"])}"></a><figcaption>{esc(c["caption"])}</figcaption>{note_html}<p><a href="{esc(c["codeText"])}">Exact code TXT</a> · source SHA-256: <code>{esc(c["sourceSha256"])}</code></p><details><summary>Read the exact code</summary><pre>{esc(raw)}</pre></details></figure>')
parts.append('<h2>Reproducibility and scope</h2><p>The source manifest records exact line ranges and file hashes. Dataset exports contain aggregates and supported labels, not private image paths or identity documents. Existing test evidence is reduced to non-secret summary lines; complete private logs remain in the repository. No credentials, private environment values or account screenshots were exported.</p><p>To regenerate from the repository: run the three Python scripts under _audit in order: collect_evidence.py, build_figures.py, build_report.py. Hardware/software-host JSON is separately collected by read-only PowerShell commands. Rebuilding is an evidence-pack operation; it does not train models, call Gemini or run application tests.</p><script>document.getElementById("search").addEventListener("input",e=>{const q=e.target.value.toLowerCase();document.querySelectorAll(".codefigure").forEach(f=>f.hidden=!f.dataset.search.includes(q))})</script></main></html>')
(OUT/'START_HERE.html').write_text('\n'.join(parts),encoding='utf-8')
(OUT/'README.txt').write_text('RentHub FYP Report Evidence — 4 December 2026\n\nOpen START_HERE.html in your browser. No server is required.\n\nChapter_5: actual implementation snippets, model architecture and machine specifications.\nChapter_6: saved training metrics, dataset statistics, historical test evidence and manual capture checklist.\nChapter_7: model responsibilities and limitations.\nSOURCE_CODE_INDEX.csv: file/function/line/caption mapping.\nsource_code_manifest.json: exact ranges and SHA-256 fingerprints.\nEach code PNG has a matching exact-code TXT.\n\nThis pack does not report caption-derived descriptions as trained-CNN output.\nNo application tests or manual workflows were newly executed.\nFull application source and private environment files were not copied.\n',encoding='utf-8')
print(json.dumps({'resultPngs':len(figs),'codePngs':len(code),'totalPngs':len(figs)+len(code),'manualCaptureCases':len(capture),'index':'START_HERE.html'}))

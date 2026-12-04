"""Render exact, numbered repository excerpts; no application files are written."""
from pathlib import Path
import csv, hashlib, html, json, math, re, textwrap
from PIL import Image, ImageDraw, ImageFont
from pygments import lex
from pygments.lexers import get_lexer_for_filename
from pygments.token import Token

ROOT=Path(__file__).resolve().parents[2];OUT=ROOT/'FYP_Report_Evidence'
BLUE='#1D4ED8';INK='#0F172A';GRAY='#475569';BORDER='#CBD5E1'
FONT=ImageFont.truetype('C:/Windows/Fonts/consola.ttf',27)
BODY=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',28)
SMALL=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',25)
TITLE=ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf',35)
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def jsonread(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def write_json(p,v):p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(v,indent=2,ensure_ascii=False),encoding='utf-8')
S=[]
def add(ch,tech,file,fn,a,b,title,caption,note=''):
    S.append(dict(chapter=ch,technology=tech,file=file,function=fn,start=a,end=b,title=title,caption=caption,note=note))
A='services/ai/app/'
F='apps/renthub_flutter/lib/'
B='services/api/src/'
add(5,'Attribute_CNN',A+'services/item_attribute_model.py','AttributeCNN.__init__; AttributeCNN.forward',10,22,'Multi-head CNN architecture','Shared EfficientNet-B0 features and global average pooling feed separate object, colour, shape and visible-element classification heads.','The architecture defines four heads; label dimensions and enabled support are reported separately in Chapter 6.')
add(5,'Attribute_CNN',A+'services/item_attribute_model.py','masked_loss',25,36,'Masked multi-task loss','Cross-entropy trains known object labels; masked binary cross-entropy excludes unknown attribute labels from supervised loss.')
add(5,'Attribute_CNN',A+'services/item_attributes.py','prepare_crop',32,56,'Foreground crop preparation','Normalized detector bounds are cropped, resized to 224 by 224 pixels and processed with approximate GrabCut foreground extraction.','GrabCut is approximate segmentation, not a learned item-part detector.')
add(5,'Attribute_CNN',A+'services/item_attributes.py','tensor_from_crop',59,65,'RGB and ImageNet normalization','OpenCV BGR crops are converted to RGB tensors and normalized with ImageNet channel statistics before CNN inference.')
add(5,'Attribute_CNN',A+'training/train_item_attributes.py','AttributeImages.__init__; AttributeImages.__getitem__',53,70,'Training targets and masks','The training dataset constructs object targets and per-attribute masks from reviewed manifest annotations.')
add(5,'Attribute_CNN',A+'training/train_item_attributes.py','train — parameter selection and optimizer',216,240,'Transfer-learning configuration','Backbone and optional object-head freezing precede AdamW optimization and optional frozen-feature caching.','Saved configurations report frozen backbones; do not describe these runs as end-to-end backbone fine-tuning.')
add(5,'Attribute_CNN',A+'training/train_item_attributes.py','train — epoch loop',246,278,'CNN training and checkpoint selection','Finite multi-head loss is backpropagated through trainable parameters, with validation loss selecting the candidate checkpoint.')
add(5,'Attribute_CNN',A+'training/train_item_attributes.py','train — candidate export',282,325,'Candidate model and evidence export','Candidate export saves weights, fingerprints, configuration, evaluation reports and manifests without automatically replacing deployed artifacts.')
add(5,'Attribute_CNN',A+'services/item_attributes.py','infer — probabilities and support gates',125,148,'Object and attribute predictions','Softmax object predictions and sigmoid attribute predictions are filtered by supported labels, thresholds and foreground availability.','Configured appearance metadata enables zero colour labels, three shapes and one visible element.')
add(5,'Grad_CAM',A+'services/item_attribute_model.py','grad_cam',40,51,'Gradient-weighted activation map','Grad-CAM weights final feature maps by spatially averaged gradients of the selected head logit, then rectifies and normalizes the activation.','The map explains a selected CNN score on a crop; it does not prove authenticity or localize every named part.')
add(5,'Grad_CAM',A+'services/item_attributes.py','infer — Grad-CAM overlay',149,167,'Heatmap overlay generation','Selected CNN activation maps are colour-mapped and blended with the prepared crop for visual explanation.')
add(5,'YOLO',A+'services/item_verification.py','original_box',143,159,'Bounding-box coordinate recovery','Detection coordinates are normalized and transformed back to the original photo orientation after rotated inference.')
add(5,'YOLO',A+'services/item_verification.py','detect_photo.run',183,212,'YOLO detection and bounding boxes','YOLO box class, confidence and original-coordinate bounds are retained as per-photo object evidence.','Detection confidence is not an accuracy percentage or an authenticity probability.')
add(5,'Photo_Risk_CNN',A+'training/train_image_risk.py','train_candidate — binary classifier',131,149,'Original photo-risk CNN','The original EfficientNet-B0 photo-risk model freezes convolutional features and replaces its classifier with a two-logit normal/risky head.','This is separate from AttributeCNN and separate from MyKad document-risk models.')
add(5,'Photo_Risk_CNN',A+'services/item_verification.py','risk_probability',275,293,'Photo-risk inference','The binary photo-risk classifier uses matching RGB preprocessing and returns the risky-class softmax score.','A normal result does not establish genuine ownership, condition or counterfeit status.')
add(5,'Local_First_Gemini',A+'services/item_local_decision.py','decide',32,94,'Local-first routing decision','Local detector/CNN agreement, model availability, photo context and quality determine review reasons and conditional fallback eligibility.')
add(5,'Local_First_Gemini',B+'modules/listing/itemAssessment.service.js','localRouting',34,45,'Freshness and routing validation','The API rejects outdated or incomplete local evidence before reusing a saved routing decision.')
add(5,'Local_First_Gemini',B+'modules/listing/itemAssessment.service.js','assessLocally — inference and persistence',61,88,'Local assessment persistence','Owned upload bytes are assessed locally; evidence is saved against the listing version and a bounded history is retained.')
add(5,'Local_First_Gemini',B+'modules/listing/itemVision.service.js','enqueueItemVision',108,139,'Explicit conditional cloud fallback','Gemini jobs require an explicit review request bound to the current input snapshot and an unresolved local fallback requirement.')
add(5,'Local_First_Gemini',B+'modules/listing/itemVision.service.js','retryItemVision',141,151,'Administrator fallback permission','Only an authenticated administrator can request the item-vision fallback for an eligible listing.')
add(5,'Visible_Description',A+'services/item_description.py','load_model',82,91,'Separate local description model','A locally cached Florence-2 model and processor are loaded without network downloads or remote model code.','Florence-2 is pretrained caption generation, not the project-trained multi-head CNN. Cite this distinction in the methodology.')
add(5,'Visible_Description',A+'services/item_description.py','describe — generation',179,198,'Visible-description generation','The local caption model generates a bounded description from the selected crop and extracts explicitly mentioned visual traits.','These descriptive traits are not calibrated CNN attribute probabilities.')
add(5,'Flutter_Owner_Admin',F+'features/live/live_item_verification_panel.dart','ItemVerificationPanel.build',27,41,'Owner evidence integration','Physical listings with a local decision reuse the shared evidence panel while hiding cloud fallback controls.')
add(5,'Flutter_Owner_Admin',F+'features/live/local_ai_evidence_panel.dart','_AppearanceDetails._labels',215,243,'Displayed attribute provenance','Visible-description traits are preferred when present; otherwise the UI uses valid supported CNN attribute outputs.','A visible colour value can come from the caption model. Do not label this combined UI as CNN-only.')
add(5,'Flutter_Owner_Admin',F+'features/live/local_ai_evidence_panel.dart','LocalAiEvidencePanel._photo',118,149,'Boxes, CNN crops and heatmaps','The shared Flutter evidence panel displays saved YOLO annotations, CNN input crops and Grad-CAM overlays.')
add(5,'Flutter_Owner_Admin',F+'features/live/admin_item_vision_panel.dart','_AdminItemVisionPanelState.build',220,245,'Administrator Gemini control','The administrator sees Use Gemini only when fallback is required and must explicitly choose it before requesting the review.')
add(5,'Local_Storage',B+'integrations/storageAdapter.js','assertStorageReadable',11,17,'Provider-aware storage guard','Each asset retains its provider; local mode blocks remote reads before a cloud storage request is attempted.')
add(5,'Local_Storage',B+'integrations/storageAdapter.js','localPath',33,40,'Persistent local path protection','Local file resolution is constrained to the configured upload root to prevent path traversal.')
add(5,'Local_Storage',B+'integrations/storageAdapter.js','storageAdapter.upload; storageAdapter.download',92,115,'Local write and provider-aware read','Local uploads use exclusive file creation while reads dispatch by the persisted asset provider and return a controlled missing-file error.')
add(5,'Local_Storage',B+'modules/upload/upload.controller.js','sendContent; authenticateLocalPublic',6,24,'Authenticated image delivery','Express returns image bytes with private no-store caching for local assets and authenticates local public-photo routes.')
add(5,'Local_Storage',B+'modules/upload/upload.service.js','uploadService.getPrivate',209,220,'Private evidence authorization','Private upload retrieval checks uploader, administrator and authorized participant access before returning the asset.')
add(5,'Local_Storage',B+'modules/upload/upload.service.js','uploadService.readOwnedReferences',86,104,'AI and OCR byte bridge','Owned listing references are resolved through their recorded storage provider into image bytes for the existing AI/OCR transport.')
add(5,'Local_Storage',F+'core/network/api_client.dart','ApiClient.downloadBytes',239,277,'Flutter protected-image retrieval','Flutter blocks paused cloud URLs and sends RentHub authentication only to trusted same-origin API downloads.')
add(5,'PowerShell_Deployment','apps/renthub_flutter/run-renthub.ps1','Resolve-RentHubStorageProvider; Assert-RentHubStorageSelection',48,60,'Storage configuration and readiness','The launcher resolves explicit/configured provider selection and checks reused APIs for the matching storage capability.')
add(5,'PowerShell_Deployment','apps/renthub_flutter/run-renthub.ps1','Sync-RentHubAndroidConnection',194,236,'Android USB API forwarding','The launcher checks the selected Android device and establishes reverse forwarding from the stable phone API port to the selected laptop port.')
add(5,'PowerShell_Deployment','apps/renthub_flutter/run-renthub.ps1','script body — API startup and environment restoration',1282,1325,'API startup supervision','Readiness checks reuse compatible APIs or start a supervised process with restored parent environment and bounded startup waiting.')
add(5,'PowerShell_Deployment','apps/renthub_flutter/run-renthub.ps1','script body — phone and services-only mode',1354,1387,'Device recovery and services-only mode','Android connection failures produce specific guidance; services-only mode keeps the supervised backend available during reconnection.')
add(5,'PowerShell_Deployment','docker-compose.yml','Not applicable: declarative services and volumes',1,27,'Declared container configuration','Docker Compose declares MongoDB, local-chain, AI and API services and their internal dependencies.','Configuration evidence only: no Docker deployment was executed. This file does not mount persistent API uploads or the configured attribute-candidate directory.')
add(5,'YOLO',A+'services/item_attributes.py','annotate',170,182,'Annotated detection image','Normalized detection bounds are mapped to image pixels and drawn with class labels and confidence before JPEG encoding.')
add(6,'Evaluation_Code',A+'training/train_item_attributes.py','evaluate',142,168,'Measured classification metrics','Evaluation computes confusion matrices and macro averages over represented object classes and positively represented attributes.','Only known attribute annotations contribute; these diagnostic metrics are not real-rental authenticity accuracy.')
add(6,'Evaluation_Code',A+'training/item_attribute_data.py','load_manifest',25,67,'Dataset leakage and annotation checks','Manifest validation checks approved labels, image hashes and cross-split groups before training.','Hash/source-group separation does not independently establish physical-item identity.')
add(6,'Automated_Testing','services/api/test/local_storage_provider.test.js','test(...) anonymous callbacks: participant access and unsafe paths',105,119,'Participant access and unsafe-path tests','API regressions cover participant-only handover/return access, path traversal, missing files and unknown providers.')
add(6,'Automated_Testing','apps/renthub_flutter/test/local_storage_client_test.dart','main — paused cloud download test',24,60,'Zero-request cloud blocking test','Flutter client tests assert that local mode rejects cloud image reads without sending download requests.')

def colour(t):
    if t in Token.Comment:return '#526475'
    if t in Token.Keyword:return '#6D28D9'
    if t in Token.Literal.String:return '#166534'
    if t in Token.Literal.Number:return '#B45309'
    if t in Token.Name.Function or t in Token.Name.Class:return '#1D4ED8'
    if t in Token.Operator:return '#9F1239'
    return INK
def wrapped(s,width):return textwrap.wrap(s,width=width,break_long_words=True,break_on_hyphens=False) or ['']
def render(part, rows, caption, target):
    width=2000;path_lines=wrapped(part['file'],125);cap_lines=wrapped(caption,125)
    top=103+len(path_lines)*34+65
    height=top+len(rows)*38+44+len(cap_lines)*36+35
    im=Image.new('RGB',(width,height),'white');d=ImageDraw.Draw(im)
    d.rectangle((0,0,width,13),fill=BLUE)
    d.text((45,32),part['title'],font=TITLE,fill=INK)
    y=96
    for line in path_lines:d.text((45,y),line,font=SMALL,fill=GRAY);y+=34
    d.text((45,y+3),f"{part['figure']}  |  {part['function']}  |  lines {part['start']}-{part['end']}",font=SMALL,fill=BLUE)
    d.line((40,top-15,width-40,top-15),fill=BORDER,width=2)
    d.rectangle((40,top-10,134,top+len(rows)*38+5),fill='#F1F5F9')
    for i,(number,continued,tokens) in enumerate(rows):
        yy=top+i*38;label='>' if continued else str(number)
        d.text((120-d.textlength(label,font=FONT),yy),label,font=FONT,fill=GRAY)
        x=154
        for t,text in tokens:
            d.text((x,yy),text,font=FONT,fill=colour(t));x+=d.textlength(text,font=FONT)
        if x>width-30:raise ValueError('Code clipping detected')
    y=top+len(rows)*38+32
    d.line((40,y-12,width-40,y-12),fill=BORDER,width=2)
    for line in cap_lines:d.text((45,y),line,font=BODY,fill=INK);y+=36
    target.parent.mkdir(parents=True,exist_ok=True);im.save(target,dpi=(300,300))
    return {'width':width,'height':height}

# Remove only this generator's previous manifest-listed exports before rebuilding.
previous=OUT/'source_code_manifest.json'
if previous.exists():
    for item in jsonread(previous):
        for key in ('png','codeText'):
            old=(OUT/item[key]).resolve()
            if not old.is_relative_to(OUT.resolve()):raise ValueError('Unsafe prior output')
            old.unlink(missing_ok=True)
manifest=[];counter={5:0,6:0}
for spec in S:
    counter[spec['chapter']]+=1;number=counter[spec['chapter']]
    file=ROOT/spec['file'];lines=file.read_text(encoding='utf-8-sig').splitlines()
    assert 1<=spec['start']<=spec['end']<=len(lines),spec
    lexer=get_lexer_for_filename(file.name)
    blocks=[];chunk=[];nvisual=0
    for n in range(spec['start'],spec['end']+1):
        raw=lines[n-1].expandtabs(4);tokens=list(lex(raw,lexer));chars=[]
        for token,value in tokens:
            for c in value.rstrip('\n') if value.endswith('\n') else value:chars.append((token,c))
        # Pygments may synthesize a final newline only. Source text itself stays exact in TXT.
        if ''.join(c for _,c in chars)!=raw:
            chars=[(Token.Text,c) for c in raw]
        visual=max(1,math.ceil(len(chars)/108))
        if chunk and nvisual+visual>26:blocks.append(chunk);chunk=[];nvisual=0
        chunk.append((n,chars));nvisual+=visual
    if chunk:blocks.append(chunk)
    for j,block in enumerate(blocks):
        suffix=chr(97+j) if len(blocks)>1 else ''
        figure=f'Figure {spec["chapter"]}.{number}{suffix}'
        key=f'{spec["chapter"]}_{number:02d}{suffix}'
        folder=OUT/f'Chapter_{spec["chapter"]}'/spec['technology']
        slug=re.sub(r'[^a-z0-9]+','_',spec['title'].lower()).strip('_')
        target=folder/f'{key}_{slug}.png';raw_code='\n'.join(lines[n-1] for n,_ in block)+'\n'
        part={**spec,'start':block[0][0],'end':block[-1][0],'figure':figure}
        caption=f'{figure}. {spec["caption"]} Source: {file.name}, lines {part["start"]}-{part["end"]}.'
        rows=[]
        for n,chars in block:
            for k in range(max(1,math.ceil(len(chars)/108))):
                selected=chars[k*108:(k+1)*108];merged=[]
                for token,c in selected:
                    if merged and merged[-1][0]==token:merged[-1]=(token,merged[-1][1]+c)
                    else:merged.append((token,c))
                rows.append((n,k>0,merged))
        dimensions=render(part,rows,caption,target)
        txt=target.with_suffix('.txt');txt.write_text(raw_code,encoding='utf-8')
        manifest.append({**part,'caption':caption,'png':target.relative_to(OUT).as_posix(),'codeText':txt.relative_to(OUT).as_posix(),
            'sourceSha256':digest(file),'excerptSha256':hashlib.sha256(raw_code.encode()).hexdigest(),'displayWrapping':'A > gutter marker continues the same source line; TXT preserves original code.',**dimensions})
write_json(OUT/'source_code_manifest.json',manifest)
with (OUT/'SOURCE_CODE_INDEX.csv').open('w',encoding='utf-8-sig',newline='') as f:
    fields=['figure','chapter','technology','title','file','function','start','end','caption','png','codeText','sourceSha256']
    w=csv.DictWriter(f,fieldnames=fields,extrasaction='ignore');w.writeheader();w.writerows(manifest)
print(json.dumps({'sourceSegments':len(S),'codePngFigures':len(manifest),'chapters':counter}))

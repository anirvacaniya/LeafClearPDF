// Runs in a private JavaScriptCore context. PDF content is always passed as bytes.
const {PDFDocument, PDFName, PDFHexString, PDFRawStream, PDFObjectCopier} = PDFLib;
const name = s => PDFName.of(s);
const save = doc => doc.save({objectsPerTick: Infinity, updateFieldAppearances: false});
// Match the pre-order identifiers from DocumentStore. Read the original tree
// before replacing it, so a rename or move retains the original destination.
function outlineSources(cat) {
    const nodes=[], seen=new Set(), stack=[cat.lookup(name('Outlines'))?.lookup(name('First'))];
    while (stack.length) {
        const node=stack.pop();
        if (!(node instanceof PDFLib.PDFDict) || seen.has(node)) continue;
        seen.add(node);
        nodes.push(node);
        stack.push(node.lookup(name('Next')),node.lookup(name('First')));
    }
    return nodes;
}
// Index both PDF 1.1 destination dictionaries and PDF 1.2 name trees.
// Retarget a copy when a bookmark moves, never a shared named destination.
function namedDestinations(cat) {
    const index = new Map(), seen = new Set();
    const add = (key, value) => {
        if (value instanceof PDFLib.PDFDict) value = value.lookup(name('D'));
        if (key?.decodeText && value instanceof PDFLib.PDFArray) index.set(key.decodeText(),value);
    };
    const legacy = cat.lookup(name('Dests'));
    if (legacy instanceof PDFLib.PDFDict) for (const k of legacy.keys()) add(k,legacy.lookup(k));
    const names = cat.lookup(name('Names'));
    const stack = names instanceof PDFLib.PDFDict ? [names.lookup(name('Dests'))] : [];
    while (stack.length) {
        const node = stack.pop();
        if (!(node instanceof PDFLib.PDFDict) || seen.has(node)) continue;
        seen.add(node);
        const pairs = node.lookup(name('Names')), kids = node.lookup(name('Kids'));
        if (pairs instanceof PDFLib.PDFArray) {
            for (let i=0;i+1<pairs.size();i+=2) add(pairs.lookup(i),pairs.lookup(i+1));
        }
        if (kids instanceof PDFLib.PDFArray) {
            for (let i=0;i<kids.size();i++) stack.push(kids.lookup(i));
        }
    }
    return index;
}
function carryTarget(ctx, src, dict, item, page, resolve) {
    if (!src) return;
    for (const k of ['C','F']) if (src.has(name(k))) dict.set(name(k),src.get(name(k)));
    const action=src.lookup(name('A'));
    const local=action instanceof PDFLib.PDFDict && String(action.lookup(name('S')))==='/GoTo';
    if (item.originalPage===item.page || (action && !local)) {
        dict.delete(name('Dest'));
        for (const k of ['Dest','A']) if (src.has(name(k))) dict.set(name(k),src.get(name(k)));
        return;
    }
    let target=local ? action.lookup(name('D')) : src.lookup(name('Dest'));
    if (target?.decodeText) target=resolve(target.decodeText());
    if (!(target instanceof PDFLib.PDFArray) || target.size()<2) return;
    const dest=target.clone(ctx);
    dest.set(0,page.ref);
    if (local) {
        const copy=action.clone(ctx);
        copy.set(name('D'),dest);
        dict.delete(name('Dest'));
        dict.set(name('A'),copy);
    } else dict.set(name('Dest'),dest);
}
function outlines(doc, items) {
    const ctx = doc.context, cat = doc.catalog;
    if (!items.length) {
        cat.delete(name('Outlines'));
        if (String(cat.lookup(name('PageMode'))) === '/UseOutlines') cat.delete(name('PageMode'));
        return;
    }
    const sources=outlineSources(cat);
    let named;
    const resolve = key => (named || (named=namedDestinations(cat))).get(key);
    const root = ctx.obj({Type: 'Outlines'});
    const rootRef = ctx.register(root);
    const nodes = [];
    const stack = [{level:-1, ref:rootRef, dict:root}];
    for (const item of items) {
        while (stack.length > 1 && stack[stack.length-1].level >= item.level) stack.pop();
        const parent = stack[stack.length-1];
        const page = doc.getPage(Math.min(doc.getPageCount(), Math.max(1,item.page))-1);
        const dict = ctx.obj({Title:PDFHexString.fromText(item.title), Parent:parent.ref, Dest:[page.ref,'Fit']});
        carryTarget(ctx,sources[item.origin],dict,item,page,resolve);
        const ref = ctx.register(dict);
        if (parent.last) {
            dict.set(name('Prev'),parent.last);
            ctx.lookup(parent.last).set(name('Next'),ref);
        } else parent.dict.set(name('First'),ref);
        parent.last = ref;
        parent.dict.set(name('Last'),ref);
        nodes.push(dict);
        stack.push({level:item.level, ref, dict});
    }
    // Count open descendants in a backwards pass, including all nested branches.
    for (let i=items.length-1; i>=0; --i) {
        const dict=nodes[i];
        const parent=dict.lookup(name('Parent'));
        const count = d => d.lookup(name('Count'))?.asNumber() || 0;
        parent.set(name('Count'),ctx.obj(count(parent) + 1 + count(dict)));
    }
    cat.set(name('Outlines'),rootRef);
    cat.set(name('PageMode'),name('UseOutlines'));
}
// Keep view positions on the same content when a page is resized.
// Preserve null coordinates, magnification and shared array identities.
function adjustDestinations(doc, factors) {
    if (!factors.size) return;
    const seen = new Set();
    const adjust = arr => {
        if (!(arr instanceof PDFLib.PDFArray) || seen.has(arr) || arr.size()<2) return;
        seen.add(arr);
        const scale = factors.get(arr.get(0));
        if (!scale) return;
        const count = new Map([['/XYZ',2],['/FitH',1],['/FitV',1],['/FitBH',1],['/FitBV',1],['/FitR',4]]).get(String(arr.get(1)));
        for (let i=2; i<2+count && i<arr.size(); i++) {
            const v = arr.lookup(i);
            if (v instanceof PDFLib.PDFNumber) arr.set(i, PDFLib.PDFNumber.of(v.asNumber()*scale));
        }
    };
    const inspect = dict => {
        if (!(dict instanceof PDFLib.PDFDict)) return;
        adjust(dict.lookup(name('Dest')));
        const action = dict.lookup(name('A'));
        if (action instanceof PDFLib.PDFDict && String(action.get(name('S')))==='/GoTo') adjust(action.lookup(name('D')));
    };
    for (const node of outlineSources(doc.catalog)) inspect(node);
    for (const arr of namedDestinations(doc.catalog).values()) adjust(arr);
    for (const page of doc.getPages()) {
        const annots = page.node.Annots();
        if (annots instanceof PDFLib.PDFArray) for (let i=0;i<annots.size();i++) inspect(annots.lookup(i));
    }
}
function layout(doc, uniform) {
    const pages=doc.getPages();
    if (uniform) {
        const widths=pages.map(p=>p.getRotation().angle%180 ? p.getMediaBox().height : p.getMediaBox().width);
        const groups=new Map();
        for (const w of widths) {
            const key=Math.round(w*2);
            if (!groups.has(key)) groups.set(key,{w,count:0});
            groups.get(key).count++;
        }
        const target=[...groups.values()].reduce((a,b)=>a.count>=b.count?a:b).w;
        const factors = new Map();
        pages.forEach((page,i)=>{
            if (!(widths[i]>0 && target>0) || Math.abs(widths[i]-target)<0.5) return;
            const factor=target/widths[i];
            factors.set(page.ref,factor);
            page.scaleContent(factor,factor);
            page.scaleAnnotations(factor,factor);
            for (const key of ['MediaBox','CropBox','TrimBox','BleedBox','ArtBox']) {
                const arr=page.node[key]();
                if (arr && arr.size()===4) page.node.set(name(key),doc.context.obj([0,1,2,3].map(j=>arr.lookup(j).asNumber()*factor)));
            }
        });
        adjustDestinations(doc,factors);
    }
    const first=pages[0], box=first.getCropBox();
    doc.catalog.set(name('OpenAction'),doc.context.obj([first.ref,'FitH',first.getRotation().angle%180?null:box.y+box.height]));
    doc.catalog.set(name('PageLayout'),name('OneColumn'));
    doc.catalog.set(name('PageMode'),name(doc.catalog.lookup(name('Outlines'))?.lookup(name('First'))?'UseOutlines':'UseNone'));
}
function oneComponent(space) {
    const kind=String(space instanceof PDFLib.PDFArray ? space.lookup(0) : space);
    if (kind==='/ICCBased') return space.lookup(1)?.dict?.lookup(name('N'))?.asNumber()===1;
    return ['/DeviceGray','/CalGray','/Indexed'].includes(kind);
}

// Shared images are processed on their first page. Include nested forms and
// masks so that a stop request can publish exactly the completed page prefix.
function firstUse(doc) {
    const pages = new Map();
    function visit(stream, page) {
        if (!stream?.dict || pages.has(stream)) return;
        pages.set(stream,page);
        resources(stream.dict.lookup(name('Resources')),page);
        for (const key of ['Mask','SMask']) visit(stream.dict.lookup(name(key)),page);
    }
    function resources(dict,page) {
        const group=dict?.lookup(name('XObject'));
        if (group instanceof PDFLib.PDFDict) {
            for (const [,ref] of group.entries()) visit(doc.context.lookup(ref),page);
        }
    }
    doc.getPages().forEach((p,i)=>resources(p.node.Resources(),i+1));
    return pages;
}

async function convert(doc, codec) {
    // Copy only eligible streams into a temporary in-memory PDF. CoreGraphics
    // resolves predictors, CCITT flags and JBIG2 globals without rasterizing a page.
    const ctx=doc.context, g4=codec==='ccitt_g4';
    const jobs=[];
    for (const [ref,stream] of ctx.enumerateIndirectObjects()) {
        if (!(stream instanceof PDFRawStream)) continue;
        const get=k=>stream.dict.lookup(name(k));
        if (String(get('Subtype'))!=='/Image') continue;
        const mask=String(get('ImageMask'))==='true';
        if (!mask && (+get('BitsPerComponent')!==1 || !oneComponent(get('ColorSpace')))) continue;
        const filter=get('Filter');
        const f=String(filter instanceof PDFLib.PDFArray && filter.size()===1 ? filter.lookup(0) : filter);
        if (!['/JBIG2Decode','/CCITTFaxDecode','/FlateDecode'].includes(f)) continue;
        if (codec==='jbig2_lossless' && f==='/JBIG2Decode') continue;
        if (g4 && f==='/CCITTFaxDecode') continue;
        jobs.push([ref,stream]);
    }
    if (!jobs.length) return 0;
    const count=doc.getPageCount(), pages=firstUse(doc);
    const pageOf = job => pages.get(job[1]) || count;
    jobs.sort((a,b)=>pageOf(a)-pageOf(b));
    let done=0;
    const temp=await PDFDocument.create({updateMetadata:false});
    const copier=PDFObjectCopier.for(ctx,temp.context);
    const images=temp.context.obj({});
    jobs.forEach(([ref],i)=>images.set(name('I'+i),copier.copy(ref)));
    temp.addPage().node.set(name('Resources'),temp.context.obj({XObject:images}));
    openImages(await save(temp));
    for (let i=0;i<jobs.length;i++) {
        while (done < pageOf(jobs[i])-1 && !stopped()) reportPage(++done);
        if (stopped()) break;
        const [ref,stream]=jobs[i], dict=stream.dict;
        const bytes=encodeImage(i);
        if (!bytes || !bytes.length) continue;
        dict.set(name('Filter'),name(g4?'CCITTFaxDecode':'JBIG2Decode'));
        dict.delete(name('DecodeParms'));
        if (g4) dict.set(name('DecodeParms'),ctx.obj({K:-1,Columns:dict.lookup(name('Width')),Rows:dict.lookup(name('Height')),BlackIs1:false}));
        ctx.assign(ref,PDFRawStream.of(dict,bytes));
    }
    return done;
}
async function edit(input, config) {
    let doc=await PDFDocument.load(input,{updateMetadata:false,parseSpeed:Infinity});
    delete globalThis.input;
    input=null;
    const count=doc.getPageCount();
    if (count!==config.count) throw Error("PDF page count mismatch");
    let kept=count;
    if (config.codec) {
        const completed=await convert(doc,config.codec);
        for (let i=completed+1;i<=count;i++) {
            if (stopped()) { kept=i-1; break; }
            reportPage(i);
        }
        if (kept && kept<count) {
            const partial=await PDFDocument.create();
            for (const p of await partial.copyPages(doc,Array.from({length:kept},(_,i)=>i))) partial.addPage(p);
            doc=partial;
        }
        if (!kept) return;
    }
    if (!config.keepOriginal || kept<count) outlines(doc,config.items.filter(b=>kept===count||b.page<=kept));
    if (config.codec) layout(doc,config.uniform);
    globalThis.output=await save(doc);
}

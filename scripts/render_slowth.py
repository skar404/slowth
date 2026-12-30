#!/usr/bin/env python3
"""Render the static Slowth site in every app locale; no runtime translation or JS."""
from pathlib import Path
from html.parser import HTMLParser
import argparse,html,json,posixpath,re,hashlib
ROOT=Path(__file__).resolve().parents[1];SITE=ROOT/'website';L10N=SITE/'localization'
LOCALES=json.loads((L10N/'locales.json').read_text());SOURCE=json.loads((L10N/'source.json').read_text())
# Languages for search engines: only these are in the sitemaps and hreflang, the others are noindex.
# To bring a language back, add it here and render again. Google takes no hreflang for fil, pcm and yue.
# https://developers.google.com/search/docs/specialty/international/localized-versions
INDEXED_LOCALES=['en','es','pt-BR','de','fr','it','ja','ko','zh-Hant','ru']
LEGACY={'en':'privacy.html','ar':'privacy-ar-SA.html','de':'privacy-de-DE.html','es-MX':'privacy-es-MX.html','fr':'privacy-fr-FR.html','hi':'privacy-hi.html','ja':'privacy-ja.html'}
POLICY_KEYS={'en':'en','ar':'ar-SA','de':'de-DE','es-MX':'es-MX','fr':'fr-FR','hi':'hi','ja':'ja'}
BASE='https://slowth.app/'
AUTHOR='https://malina.page/'  # in the same languages; links lead to the page in the reader's language, the schema to the main address
STYLE_REVISIONS = {
 name: hashlib.sha256((SITE/name).read_bytes()).hexdigest()[:12]
 for name in ('studio.css', 'style.css', 'privacy.css')
}
POLICY=json.loads((SITE/'privacy-content.json').read_text())
# How-to guides are localized like the other page types.
GUIDES=['block-youtube-shorts','block-instagram-reels']
PAGES=['index','support','privacy']+GUIDES

class FAQParser(HTMLParser):
 """Extract visible question/answer text from the rendered FAQ, in display order."""
 def __init__(self):
  super().__init__(convert_charrefs=True)
  self.in_faq=False;self.in_summary=False;self.current=None;self.pairs=[]
 def handle_starttag(self,tag,attrs):
  if tag=='section' and dict(attrs).get('id')=='faq':self.in_faq=True
  if not self.in_faq:return
  if tag=='details':self.current={'question':[],'answer':[]}
  if tag=='summary':self.in_summary=True
  if tag in {'br','p'} and self.current is not None:self.handle_data(' ')
 def handle_endtag(self,tag):
  if not self.in_faq:return
  if tag=='summary':self.in_summary=False
  if tag=='details' and self.current is not None:
   self.pairs.append({key:' '.join(''.join(parts).split()) for key,parts in self.current.items()})
   self.current=None
  if tag=='p' and self.current is not None:self.handle_data(' ')
  if tag=='section':self.in_faq=False
 def handle_data(self,data):
  if self.in_faq and self.current is not None:self.current['question' if self.in_summary else 'answer'].append(data)

def faq_pairs(document):
 parser=FAQParser();parser.feed(document);return parser.pairs

def path(locale,page):
 if page=='privacy' and locale in LEGACY:return LEGACY[locale]
 if locale=='en':return 'index.html' if page=='index' else page+'.html'
 return locale+'/'+('index.html' if page=='index' else page+'.html')
def url(locale,page):
 name=path(locale,page);return BASE+(name[:-10] if name.endswith('index.html') else name)
def is_english(locale):return locale=='en' or REGIONAL.get(locale)=='en'
def canonical(locale,page):
 """British, Australian and Canadian English repeat the main English page."""
 return url('en' if is_english(locale) else locale,page)
def noindex(locale,page):return not is_english(locale) and (page=='privacy' or locale not in INDEXED_LOCALES)
def clustered(locale,page):
 """In the sitemap of its language and in hreflang. The policy is in neither."""
 return page!='privacy' and locale in INDEXED_LOCALES
def alternates(locale,page):
 if not clustered(locale,page) or len(INDEXED_LOCALES)==1:return {}
 return {**{code:url(code,page) for code in INDEXED_LOCALES},'x-default':url('en',page)}
def sitemaps():
 """sitemap.xml lists the sitemaps of the languages; hreflang is in HTML only."""
 head='<?xml version="1.0" encoding="UTF-8"?>\n';ns=' xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
 out={'sitemap.xml':head+'<sitemapindex'+ns+''.join(f'  <sitemap><loc>{BASE}sitemap-{l}.xml</loc></sitemap>\n' for l in INDEXED_LOCALES)+'</sitemapindex>\n'}
 for l in INDEXED_LOCALES:
  out[f'sitemap-{l}.xml']=head+'<urlset'+ns+''.join(f'  <url><loc>{url(l,p)}</loc></url>\n' for p in PAGES if clustered(l,p))+'</urlset>\n'
 return out
def rel(current,target):return posixpath.relpath(target,posixpath.dirname(current) or '.')
# A home page is linked by its canonical address, / or /ru/, not by the name of its file.
def link(current,locale,page):return url(locale,page)[len(BASE)-1:] if page=='index' else rel(current,path(locale,page))
def key(s,kind='text'):return 's'+hashlib.sha256((kind+':'+s).encode()).hexdigest()[:12]
def text(messages,s):return html.unescape(messages[key(s)])
# The menu is the same on every site of malina.page: these languages, then a line, then the others by name.
# A regional variant stands next to its language.
FIRST=['en','be','uk','es','de','fr','pt-BR','ja','zh-Hans','ru']
REGIONAL={'ar-EG':'ar','en-AU':'en','en-CA':'en','en-GB':'en','es-MX':'es','fr-CA':'fr'}
def by_name(codes):return sorted(codes,key=lambda code:LOCALES[code]['name'])
def with_regions(codes):return [c for code in codes for c in [code]+by_name(r for r,base in REGIONAL.items() if base==code)]
MENU=[with_regions(FIRST),with_regions(by_name(set(LOCALES)-set(FIRST)-set(REGIONAL)))]
assert sorted(sum(MENU,[]))==sorted(LOCALES),'a language is missing from the menu'
def chooser(locale,page,messages):
 current=path(locale,page);name=html.escape(LOCALES[locale]['name'])
 def item(code):return '<a href="'+link(current,code,page)+'" lang="'+code+'" hreflang="'+code+'"'+(' aria-current="page"' if code==locale else '')+'><bdi>'+html.escape(LOCALES[code]['name'])+'</bdi></a>'
 links='\n<hr>\n'.join('\n'.join(map(item,group)) for group in MENU)
 language=html.escape(text(messages,'Language'),quote=True)
 return '<details class="language-switcher"><summary aria-label="'+language+': '+name+'"><bdi>'+name+'</bdi></summary><nav class="language-menu" aria-label="'+language+'">'+links+'</nav></details>'

def legacy_messages(locale,messages):
 """Keep the seven existing policy translations verbatim while updating navigation."""
 code=POLICY_KEYS.get(locale)
 if not code:return messages
 original=POLICY['en'];target=POLICY[code];pairs={}
 def walk(a,b):
  if isinstance(a,str):pairs[a]=b
  elif isinstance(a,dict):
   for k in a:walk(a[k],b[k])
  elif isinstance(a,list):
   for x,y in zip(a,b):walk(x,y)
 walk(original,target)
 out=dict(messages)
 for k,row in SOURCE.items():
  raw=html.unescape(row['source'])
  if raw in pairs:out[k]=html.escape(pairs[raw],quote=False) if row['format']=='html' else pairs[raw]
  if raw=='Slowth — Privacy Policy':out[k]='Slowth — '+html.escape(target['title'],quote=False)
 for k,field in [('s7e43887e537a','githubLabel'),('s8427a6df8dbb','cloudflareLabel')]:
  out[k]=SOURCE[k]['source'].replace(original[field],html.escape(target[field],quote=False))
 out['s6d142708016c']=SOURCE['s6d142708016c']['source'].replace('Email:',html.escape(target['emailLabel'],quote=False)+':')
 return out

DIGIVATED_BADGE=' · <a href="https://digivated.com/projects/listing/8252ab36-cf35-457d-9046-7fe4e4366071" data-digivated-project="8252ab36-cf35-457d-9046-7fe4e4366071">[ listed on Digivated ]</a>'
# LaunchNest's verifier requires the image from launchnest.io (a proxied copy fails it).
# Lazy loading skips the request for visitors who never reach the footer; no Referer is sent.
LAUNCHNEST_BADGE='<a class="footer-badge" href="https://launchnest.io/p/slowth" style="float:right;line-height:0;opacity:.55;filter:grayscale(1)"><img src="https://launchnest.io/api/badge/dr?domain=slowth.app&amp;style=tiny&amp;shape=rect&amp;color=light" loading="lazy" referrerpolicy="no-referrer" alt="slowth.app on LaunchNest" width="218" height="20"></a>'

def render(locale,page,messages):
 current=path(locale,page);prefix='../' if '/' in current else ''
 if page=='privacy':messages=legacy_messages(locale,messages)
 template=(L10N/'templates'/('guides/' if page in GUIDES else '')/(page+'.html')).read_text()
 if page=='index':
  schema=json.loads((L10N/'schema.json').read_text())
  def tr(v):
   if isinstance(v,str) and re.fullmatch(r'\{\{s[a-f0-9]+\}\}',v):return html.unescape(messages[v[2:-2]])
   if isinstance(v,list):return [tr(x) for x in v]
   if isinstance(v,dict):return {k:tr(x) for k,x in v.items()}
   return v
  schema=tr(schema);schema['url']=url(locale,page);schema['inLanguage']=locale
  template=template.replace('{{SCHEMA}}','<script type="application/ld+json">\n'+json.dumps(schema,ensure_ascii=False,indent=2).replace('</','<\\/')+'\n</script>')
 # LaunchNest and Digivated verify their badges on the listed URL only (https://slowth.app/), so only the English home carries them.
 template=template.replace('{{FOOTER_BADGE}}',DIGIVATED_BADGE+LAUNCHNEST_BADGE if (locale,page)==('en','index') else '')
 def substitute(m):
  k=m[1];v=messages[k];return html.escape(v,quote=True) if SOURCE[k]['format']=='text' else v
 result=re.sub(r'\{\{(s[a-f0-9]+)\}\}',substitute,template)
 assert '{{' not in result,(locale,page,'unfilled template')
 result=re.sub(r'<html\b[^>]*>',f'<html lang="{locale}" dir="{LOCALES[locale]["direction"]}">',result,count=1)
 result=result.replace('<body>', '<body class="localized">' if locale!='en' else '<body>')
 # Rewrite only the site's own relative paths; preserve mailto/external links and fragments.
 def href(m):
  value=html.unescape(m[1]);base,sep,anchor=value.partition('#')
  if base in ['index.html','support.html','privacy.html']:
   target={'index.html':'index','support.html':'support','privacy.html':'privacy'}[base]
   value=link(current,locale,target)+(sep+anchor if sep else '')
  elif base[:-5] in GUIDES and base.endswith('.html'):
   value=rel(current,path(locale,base[:-5]))+(sep+anchor if sep else '')
  elif base.startswith('privacy-') and base.endswith('.html'):
   value=rel(current,base)+(sep+anchor if sep else '')
  elif base in STYLE_REVISIONS:value=prefix+base+'?v='+STYLE_REVISIONS[base]
  elif base=='sitemap.xml' or base.startswith('img/'):value=prefix+value
  elif value==AUTHOR:value=AUTHOR+('' if locale=='en' else locale+'/')
  return 'href="'+html.escape(value,quote=True)+'"'
 result=re.sub(r'href="([^"]*)"',href,result)
 result=re.sub(r'src="(img/[^"]+)"',lambda m:'src="'+prefix+m[1]+'"',result)
 result=re.sub(r'srcset="([^"]+)"',lambda m:'srcset="'+', '.join(prefix+x.strip() if x.strip().startswith('img/') else x.strip() for x in m[1].split(','))+'"',result)
 robots='<meta name="robots" content="noindex">' if noindex(locale,page) else ''
 result=re.sub(r'<link rel="canonical"[^>]*>',robots+f'<link rel="canonical" href="{canonical(locale,page)}">',result)
 result=re.sub(r'<meta property="og:url"[^>]*>',f'<meta property="og:url" content="{url(locale,page)}">',result)
 result=re.sub(r'<link rel="alternate"[^>]*>\s*','',result)
 result=result.replace('</head>',''.join(f'<link rel="alternate" hreflang="{code}" href="{to}">\n' for code,to in alternates(locale,page).items())+'</head>')
 language=chooser(locale,page,messages)
 result=result.replace('</nav></header>','</nav>'+language+'</header>',1)
 if locale!='en':
  result=re.sub(r'(<h[12]\b[^>]*>)(.*?)(</h[12]>)',lambda m:m[1]+re.sub(r'<br\s*/?>',' ',m[2])+m[3],result,flags=re.S)
  if page=='index':
   result=result.replace('<span class="copyright">','<p class="screenshot-language-note">'+html.escape(text(messages,'App screenshots are shown in English.'))+'</p><span class="copyright">')
 if page=='index':
  pairs=faq_pairs(result)
  assert pairs and all(pair['question'] and pair['answer'] for pair in pairs),(locale,'empty FAQ')
  faq={'@context':'https://schema.org','@type':'FAQPage','@id':url(locale,page)+'#faq',
       'url':url(locale,page),'inLanguage':locale,
       'mainEntity':[{'@type':'Question','name':pair['question'],
                      'acceptedAnswer':{'@type':'Answer','text':pair['answer']}} for pair in pairs]}
  script='<script type="application/ld+json">\n'+json.dumps(faq,ensure_ascii=False,indent=2).replace('</','<\\/')+'\n</script>\n'
  result=result.replace('</head>',script+'</head>')
 return result

def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--check',action='store_true');parser.add_argument('--page',choices=PAGES);parser.add_argument('--locales',nargs='+');args=parser.parse_args()
 count=0;paths=[]
 for locale in args.locales or LOCALES:
  messages=json.loads((L10N/'messages'/f'{locale}.json').read_text())
  assert messages.keys()==SOURCE.keys(),f'Missing or obsolete translations: {locale}'
  for page in [args.page] if args.page else PAGES:
   content=render(locale,page,messages);name=path(locale,page);target=SITE/name
   if args.check:assert target.read_text()==content,f'Regenerate {name}'
   else:target.parent.mkdir(parents=True,exist_ok=True);target.write_text(content)
   paths.append(name);count+=1
 if not args.page and not args.locales:
  # The five shortcut URLs keep their manifest identity. Ship their UI copy
  # locally; the early app redirect never waits for this optional UI bundle.
  shortcut_keys=json.loads((L10N/'shortcut-messages.json').read_text())
  catalogs={}
  for locale,info in LOCALES.items():
   messages=json.loads((L10N/'messages'/f'{locale}.json').read_text())
   catalogs[locale]={'direction':info['direction'],'messages':{name:messages[k] for name,k in shortcut_keys.items()}}
  content='// Generated by scripts/render_slowth.py. Edit website/localization/messages instead.\n'
  content+='globalThis.slowthShortcutTranslations = '+json.dumps(catalogs,ensure_ascii=False,separators=(',',':')).replace('</','<\\/')+';\n'
  target=SITE/'shortcuts/translations.js'
  if args.check:assert target.read_text()==content,'Regenerate shortcut translations'
  else:target.write_text(content)
  maps=sitemaps();old={p.name for p in SITE.glob('sitemap-*.xml')}-set(maps)
  if args.check:
   assert not old,('Sitemaps of languages that are not in INDEXED_LOCALES',old)
   for name,content in maps.items():assert (SITE/name).read_text()==content,'Regenerate '+name
  else:
   for name in old:(SITE/name).unlink()
   for name,content in maps.items():(SITE/name).write_text(content)
 print(('Checked' if args.check else 'Rendered'),count,'pages')
if __name__=='__main__':main()

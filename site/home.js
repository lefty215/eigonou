// トップページの動き。英文と問題は、アプリの教材から取ったもの
(function(){
var $=function(s,e){return(e||document).querySelector(s)},$$=function(s,e){return[].slice.call((e||document).querySelectorAll(s))};
var CV='<svg viewBox="0 0 12 12" width="10" height="10" style="margin-right:4px" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M1.5 4L6 8.5 10.5 4"/></svg>';$('#hm').insertAdjacentHTML('afterbegin',CV);
var CAT=[["A gray cat came","to my window","one night."],["It had a red collar","around its neck."],["A small note was tied","to the collar."],["It said","the cat's name was Milo."]];
function wl(t,from){return t.split(' ').map(function(w,n){var e=document.createElement('span');e.textContent=w;e.style.setProperty('--n',n);return e})}
// 見えている間だけ動かす
function seen(el,on,off){var v=false;new IntersectionObserver(function(x){x.forEach(function(r){if(r.isIntersecting!==v){v=r.isIntersecting;v?on():off&&off()}})},{threshold:.35}).observe(el)}
function stack(cd,c,k){cd.innerHTML='';c.slice(0,k+1).forEach(function(t,i){wl(t).forEach(function(e){if(i===k&&k>0)e.className='new';cd.append(e,' ')})})}
var secs=function(t){return Math.max(2,.8+.4*t.split(' ').length)*1000};
// 最初の画面
(function(){var r=$('#h1p'),cd=$('.cd',r),s=0,k=0,t;function draw(){stack(cd,CAT[s],k);$('.ps',r).textContent=(s+1)+' / 4';$('.ch0',r).innerHTML=CV+'チャンク'+(k+1)}
function nx(){clearTimeout(t);if(k<CAT[s].length-1)k++;else{k=0;s=(s+1)%4}draw();step()}$('.bt',r).onclick=nx;
function step(){t=setTimeout(nx,k===CAT[s].length-1?2800:1700)}draw();seen(r,step,function(){clearTimeout(t)})})();
// 聞けない場面
'She left her bag on the train this morning.'.split(' ').forEach(function(w,n){var e=document.createElement('span');e.style.setProperty('--n',n);e.innerHTML=w+'<em lang="ja">知ってる</em>';$('#scr').append(e)});
// 1回だけ流す。もう一度は、ボタンを押したとき
'She left her bag on the train this morning.'.split(' ').forEach(function(w,n){var e=document.createElement('span');e.style.setProperty('--n',n);e.textContent=w;$('.hear').append(e)});
var ht;function hear(){var l=$('.lis'),w=$('.wave',l);clearTimeout(ht);l.classList.remove('fin');w.classList.remove('go');void w.offsetWidth;w.classList.add('go');ht=setTimeout(function(){l.classList.add('fin')},8300)}$('#again').onclick=hear;
var bt;function back(){var e=$('.er');clearTimeout(bt);e.classList.remove('go','fin');void e.offsetWidth;e.classList.add('go');bt=setTimeout(function(){e.classList.add('fin')},5800)}$('#back').onclick=back;
var A={back:function(){back()},on:function(e){e.classList.add('on')},listen:function(e){hear()},swap:function(e){play()}};
$$('[data-v]').forEach(function(e){var o=new IntersectionObserver(function(x){if(x[0].isIntersecting){o.disconnect();A[e.dataset.v](e)}},{threshold:.45});o.observe(e)});
// 語順を直す場面
var sw=$('#sw'),tm=[];function play(){tm.forEach(clearTimeout);tm=[];sw.classList.remove('go');var b=$('.swap',sw),svg=$('svg',b),E=$$('.e span',b),J=$$('.j span',b),R=b.getBoundingClientRect(),map=[0,3,2,1],col=['#fff','#fbe9a0','#f9d3de','#c4e3f6'];svg.innerHTML='';J.forEach(function(j){j.classList.remove('on')});void sw.offsetWidth;sw.classList.add('go');
 map.forEach(function(ei,ji){var a=E[ei].getBoundingClientRect(),c=J[ji].getBoundingClientRect(),x1=a.left+a.width/2-R.left,y1=a.bottom-R.top+3,x2=c.left+c.width/2-R.left,y2=c.top-R.top-3,p=document.createElementNS('http://www.w3.org/2000/svg','path');p.setAttribute('d','M'+x1+' '+y1+'C'+x1+' '+(y1+40)+' '+x2+' '+(y2-40)+' '+x2+' '+y2);p.setAttribute('pathLength',1);p.style.stroke=col[ji];svg.append(p);
 tm.push(setTimeout(function(){p.classList.add('on')},500+ji*1700),setTimeout(function(){J[ji].classList.add('on')},1200+ji*1700))})}
$('.re',sw).onclick=play;
var W=innerWidth;addEventListener('resize',function(){if(innerWidth!==W){W=innerWidth;if(sw.classList.contains('go'))play()}});
// 読む
(function(){var r=$('#rd'),cd=$('.cd',r),bs=$('.bs',r),sg=$$('.sg button',r),mode=0,s=0,k=0,t=null,vis=false;
function btn(l){bs.innerHTML='';l.forEach(function(b){var e=document.createElement('button');e.className='bt '+b[2];e.textContent=b[0];e.onclick=b[1];bs.append(e)})}
function meta(){$('.ps',r).textContent=(s+1)+' / 4';$('.ch0',r).textContent='チャンク'+(k+1)}
function gone(){var o=$('.in',cd);$$('.out,.ask',cd).forEach(function(x){x.remove()});if(!o)return false;o.className='ly out';o.setAttribute('aria-hidden','true');setTimeout(function(){o.remove()},1200);return true}
function draw(){clearTimeout(t);meta();var c=CAT[s],last=k===c.length-1;
 if(mode===0)stack(cd,c,k);else{var h=gone();if(!h)cd.innerHTML='';var d=document.createElement('div');d.className='ly in';d.style.setProperty('--d',h?'.6s':'0s');wl(c[k]).forEach(function(e){d.append(e,' ')});cd.append(d);if(mode===2){btn([]);if(vis)wait(h)}}
 if(mode<2)last?judge():btn([['次へ',function(){k++;draw()},'m']])}
function wait(h){clearTimeout(t);t=setTimeout(function(){if(k<CAT[s].length-1){k++;draw()}else{gone();var a=document.createElement('p');a.className='ask';a.lang='ja';a.textContent='英文の意味をつかめましたか？';cd.append(a);judge()}},secs(CAT[s][k])+(h?600:0))}
function judge(){btn([['分かった',function(){s=(s+1)%4;k=0;draw()},'m'],['もう一度',function(){k=0;draw()},'l'],['分からないけど進む',function(){s=(s+1)%4;k=0;draw()},'p']])}
sg.forEach(function(b,i){b.onclick=function(){mode=i;k=0;sg.forEach(function(x,j){x.setAttribute('aria-pressed',i===j)});cd.innerHTML='';draw()}});draw();
seen(r,function(){vis=true;if(mode===2&&$('.in',cd))wait(false)},function(){vis=false;clearTimeout(t)})})();
// 後乗せ
(function(){var P=[["I opened the window",""],["in the kitchen","場所を後乗せする"],["because it was hot","理由を後乗せする"]],k=0;function d(){var g=$('#gs');g.innerHTML='';var n=0;for(var i=0;i<=k;i++){var w=P[i][0];n+=w.split(' ').length;var e=document.createElement('span');if(i&&i===k)e.className='a';e.textContent=w+(i===k?'.':'');g.append(e,' ')}$('#gn').textContent=n+'語の文';$('#gb').textContent=k<2?P[k+1][1]:'最初の文に戻す'}
$('#gb').onclick=function(){k=(k+1)%3;d()};d()})();
// 書く
(function(){var r=$('#wr'),b=$('.body',r),sg=$$('.sg button',r);
function el(t,c,x,l){var e=document.createElement(t);if(c)e.className=c;e.textContent=x||'';if(l)e.lang=l;return e}
function choice(o,done){var g=el('div','ch');o.c.forEach(function(x,i){var e=el('button','bt',x,'en');e.onclick=function(){$$('button',g).forEach(function(q,j){q.disabled=true;if(j===o.a)q.classList.add('ok')});if(i!==o.a)e.classList.add('ng');done(i===o.a)};g.append(e)});return g}
var T=[function(){b.innerHTML='';b.append(el('p','q','雨のせいで外出できなかった。'));b.append(choice({c:["The park","The trip","My house","The rain"],a:3},function(){b.append(el('p','ans','The rain kept me from going out.','en'),el('p','sm','外出を妨げた雨を、主語にします。'))}))},
function(){var W=["cold","I","my","water.","put","in","feet","the"],A="I put my feet in the cold water.",sel=[];b.innerHTML='';b.append(el('p','q','私は冷たい水に足をひたしました。'));var a=el('div','tl a'),p=el('div','tl'),m=el('p','sm','単語を順に押して、文を作ります。put の練習です。');b.append(a,p,m);
 function d(){a.innerHTML='';p.innerHTML='';W.forEach(function(w,i){if(sel.indexOf(i)<0){var e=el('button','',w,'en');e.onclick=function(){sel.push(i);d()};p.append(e)}});sel.forEach(function(i,n){var e=el('button','',W[i],'en');e.onclick=function(){sel.splice(n,1);d()};a.append(e)});
 if(sel.length===W.length)m.textContent=sel.map(function(i){return W[i]}).join(' ')===A?'正解です。':'順番が違います。単語を押すと戻せます。';else m.textContent='単語を順に押して、文を作ります。put の練習です。'}d()},
function(){var S=[["駅で",["on the station","at the station"],1],["7時に",["at seven","on seven"],0]],core="I met a friend",k=0;function d(){b.innerHTML='';var s=el('p','ans',core+(k===2?'.':''),'en');s.style.minHeight='84px';b.append(s);if(k===2){b.append(el('p','sm','短い文に、2つ後乗せできました。'));var x=el('button','bt m','もう一度');x.onclick=function(){k=0;core="I met a friend";d()};b.append(x);return}b.append(el('p','q',S[k][0]));b.append(choice({c:S[k][1],a:S[k][2]},function(){setTimeout(function(){if(!b.contains(s))return;core+=' '+S[k][1][S[k][2]];k++;d()},900)}))}d()}];
sg.forEach(function(x,i){x.onclick=function(){sg.forEach(function(y,j){y.setAttribute('aria-pressed',i===j)});T[i]()}});T[0]()})();
// 測れる
[[5,98],[6,96],[7,94],[8,88],[9,71],[10,54]].forEach(function(x,n){var d=document.createElement('div');if(x[0]===8)d.className='now';d.innerHTML='<span>'+x[0]+'語</span><i style="--v:'+x[1]+'%;--n:'+n+'"></i><span>'+x[1]+'%</span>';$('#ms').append(d)});
})();

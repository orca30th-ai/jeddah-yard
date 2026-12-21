// Tells the Azone page that WhatsApp can be shown inside it on this computer.
const azMark=()=>{const h=document.documentElement;if(!h)return false;h.setAttribute('data-azone-wa','1');return true};
if(!azMark())new MutationObserver((r,o)=>{if(azMark())o.disconnect()}).observe(document,{childList:true});
document.addEventListener('DOMContentLoaded',azMark);

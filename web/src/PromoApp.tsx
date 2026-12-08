import { createRoot } from 'react-dom/client'
import './style.css'
import './promo.css'

function PromoApp() {
  return <div className="promo">
    <a className="skip-link" href="#icerik">İçeriğe geç</a>
    <header className="header">
      <a className="brand" href="#" aria-label="DriveIt ana sayfa">DRIVE<span>IT</span><i>.</i></a>
      <a className="promo-nav" href="#kesfet">DriveIt’ı keşfet ↗</a>
    </header>
    <main id="icerik">
      <section className="hero" aria-labelledby="hero-title">
        <div className="hero-image"/>
        <div className="hero-content">
          <div className="eyebrow"><span className="dot"/> HER YOL BİR HİKÂYE</div>
          <h1 id="hero-title">Yol senin<br/><em>hikâyen.</em></h1>
          <p>Sürüşlerini hatırlamak, keşfettiğin yolları yeniden görmek ve yolculuğuna farklı bir açıdan bakmak için DriveIt.</p>
          <div className="actions"><a className="button" href="#kesfet">Hikâyeyi keşfet <span aria-hidden="true">↓</span></a></div>
        </div>
        <div className="hero-bottom"><span>DRIVEIT / YAKINDA</span><span>YOLA OLAN MERAKLA</span></div>
      </section>
      <section className="intro wrap" id="kesfet" aria-labelledby="intro-title">
        <div><div className="eyebrow orange">SÜRÜŞTEN DAHA FAZLASI</div><h2 id="intro-title">Gittiğin yollar<br/><em>sende kalsın.</em></h2></div>
        <p>Her viraj, her kilometre yeni bir iz bırakır. DriveIt, sürüş geçmişini ve keşiflerini bir araya getiren bir mobil uygulama olarak geliştiriliyor.</p>
      </section>
      <section className="wrap" aria-label="DriveIt deneyimi">
        <div className="cards">
          <article><span>01 / HATIRLA</span><h2>Sürüşlerin</h2><p>Yolculuklarına dön, geride bıraktığın yolları yeniden keşfet.</p></article>
          <article><span>02 / KEŞFET</span><h2>DriveIt Gezegeni</h2><p>Keşfettiğin yolları harita üzerinde yeni bir bakışla gör.</p></article>
          <article><span>03 / GÖZLEMLE</span><h2>Sürüş skoru</h2><p>Sürüş deneyimine ait değerlendirmelerle yolculuğunu daha yakından tanı.</p></article>
        </div>
      </section>
      <section className="feature-showcase wrap">
        <div className="feature-image"><img src="/world.png" loading="lazy" alt="Yollarla çevrelenmiş bir gezegenin DriveIt illüstrasyonu"/><span>KEŞFET / KENDİ YOLCULUĞUN</span></div>
        <div className="feature-copy"><div className="eyebrow orange">HAZIRLIKLAR SÜRÜYOR</div><h2>Bir sonraki yol<br/><em>seni bekliyor.</em></h2><p>Mobil uygulama için yayın hazırlıklarımız sürüyor. Bu site şu anda yalnız tanıtım amaçlıdır.</p><p className="notice">Bu sayfada kayıt, giriş, indirme veya hesap silme başvurusu alınmıyor. Hukuki belgeler ve başvuru kanalları hazır olduklarında ayrıca duyurulacak.</p></div>
      </section>
    </main>
    <footer><div><a className="brand" href="#">DRIVE<span>IT</span><i>.</i></a><p>Her yol, anlatılmaya değer.</p></div><div className="footer-links"><a href="#kesfet">DriveIt hakkında ↑</a></div><small>© {new Date().getFullYear()} DriveIt · Tanıtım sayfası</small></footer>
  </div>
}

createRoot(document.getElementById('root')!).render(<PromoApp/> )

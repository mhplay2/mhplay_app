import {createRoot} from 'react-dom/client';
import {registerSW} from 'virtual:pwa-register';
import TaquillaApp from './TaquillaApp.tsx';
import {isCapacitorNative} from './lib/mobileBridge';
import './index.css';

if (!isCapacitorNative()) {
  registerSW({immediate: true});
}

createRoot(document.getElementById('root')!).render(<TaquillaApp />);

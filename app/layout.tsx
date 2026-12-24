import './globals.css';
export const metadata = { title: 'مين صاحب السالفة؟' };
export default function Layout({ children }: { children: React.ReactNode }) {
  return <html lang="ar" dir="rtl"><body>{children}</body></html>;
}

import './globals.css';
import logo from './assets/hubblefly-official-logo.png';

export const metadata = {
  title: 'HFT-OS',
  icons: { icon: logo.src },
  description: 'HFT-OS — inventory and shopfloor operations'
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}

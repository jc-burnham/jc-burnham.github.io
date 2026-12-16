import VersoBlog
import JcbSite

open Verso Genre Blog Site Syntax

def jcbSite : Site := site JcbSite.FrontPage /
  static "static" ← "static_files"
  static "images" ← "images"
  static "CNAME" ← "site_root/CNAME"
  static "robots.txt" ← "site_root/robots.txt"
  static "favicon.svg" ← "static_files/favicon.svg"
  "about" JcbSite.About
  "posts" JcbSite.Posts with
    JcbSite.Posts.HelloVerso

def main := JcbSite.generate jcbSite
